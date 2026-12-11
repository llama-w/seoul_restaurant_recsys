from semas.reader import ReadStats, parse_rows, read_csv, read_csvs

HEADER = [
    "상가업소번호",
    "상호명",
    "지점명",
    "상권업종대분류코드",
    "상권업종소분류코드",
    "지번주소",
    "도로명주소",
    "경도",
    "위도",
]


def row(**overrides):
    base = {
        "상가업소번호": "A1",
        "상호명": "예시식당",
        "지점명": "",
        "상권업종대분류코드": "I2",
        "상권업종소분류코드": "I20101",
        "지번주소": "서울특별시 성동구 성수동1가 656-297",
        "도로명주소": "서울특별시 성동구 왕십리로 114",
        "경도": "127.0447",
        "위도": "37.5476",
    }
    return {**base, **overrides}


def parse(rows):
    stats = ReadStats()
    return list(parse_rows(rows, stats)), stats


def test_only_food_rows_are_returned():
    restaurants, stats = parse(
        [row(상가업소번호="A1"), row(상가업소번호="A2", 상권업종대분류코드="G2")]
    )

    assert [r.source_id for r in restaurants] == ["A1"]
    assert stats.read == 2
    assert stats.food == 1


def test_maps_fields():
    (r,), _ = parse([row()])

    assert r.source == "semas"
    assert r.source_id == "A1"
    assert r.name == "예시식당"
    assert r.category_code == "KOREAN"
    assert r.raw_category == "I20101"
    assert r.road_address == "서울특별시 성동구 왕십리로 114"
    assert r.jibun_address == "서울특별시 성동구 성수동1가 656-297"
    assert (r.lng, r.lat) == (127.0447, 37.5476)
    assert r.is_active is True


def test_name_includes_branch_when_present():
    (with_branch, without_branch), _ = parse(
        [row(지점명="서울숲점"), row(상가업소번호="A2", 지점명="  ")]
    )

    assert with_branch.name == "예시식당 서울숲점"
    assert without_branch.name == "예시식당"


def test_empty_addresses_become_none():
    (r,), _ = parse([row(지번주소="", 도로명주소=" ")])

    assert r.road_address is None
    assert r.jibun_address is None


def test_unmapped_small_category_falls_back_to_etc_with_warning():
    (r,), stats = parse([row(상권업종소분류코드="I29999")])

    assert r.category_code == "ETC"
    assert r.raw_category == "I29999"
    assert stats.unmapped == 1


def test_excluded_small_categories_are_skipped_and_counted():
    restaurants, stats = parse(
        [
            row(상가업소번호="A1", 상권업종소분류코드="I21101"),  # 일반 유흥주점
            row(상가업소번호="A2", 상권업종소분류코드="I21102"),  # 무도 유흥주점
            row(상가업소번호="A3", 상권업종소분류코드="I20701"),  # 구내식당
            row(상가업소번호="A4", 상권업종소분류코드="I21103"),  # 맥줏집은 남는다
        ]
    )

    assert [r.source_id for r in restaurants] == ["A4"]
    assert (stats.food, stats.excluded, stats.unmapped) == (4, 3, 0)


def test_rows_with_invalid_coordinates_are_skipped_and_counted():
    rows = [
        row(상가업소번호="ok"),
        row(상가업소번호="empty", 경도="", 위도=""),
        row(상가업소번호="text", 경도="abc", 위도="37.5"),
        row(상가업소번호="range", 경도="200", 위도="37.5"),
        row(상가업소번호="lat-range", 경도="127.0", 위도="91"),
        row(상가업소번호="zero", 경도="0", 위도="0"),
        row(상가업소번호="nan", 경도="nan", 위도="37.5"),
    ]

    restaurants, stats = parse(rows)

    assert [r.source_id for r in restaurants] == ["ok"]
    assert stats.skipped_coord == 6


def test_read_csv_streams_utf8_file_with_bom(tmp_path):
    path = tmp_path / "sample.csv"
    lines = [",".join(f'"{h}"' for h in HEADER)]
    lines.append(
        '"A1","커피집","강남점","I2","I21201","지번","도로명","127.03","37.49"'
    )
    lines.append('"A2","옷가게","","G2","G21503","지번","도로명","127.03","37.49"')
    path.write_text("\n".join(lines) + "\n", encoding="utf-8-sig")
    stats = ReadStats()

    restaurants = list(read_csv(path, stats))

    assert [(r.source_id, r.name, r.category_code) for r in restaurants] == [
        ("A1", "커피집 강남점", "CAFE")
    ]
    assert stats.read == 2


def test_read_csvs_chains_several_files_into_one_snapshot(tmp_path):
    paths = []
    for i, region in enumerate(["seoul", "gyeonggi"]):
        path = tmp_path / f"{region}.csv"
        lines = [",".join(f'"{h}"' for h in HEADER)]
        lines.append(
            f'"B{i}","식당{i}","","I2","I20101","지번","도로명","127.03","37.49"'
        )
        path.write_text("\n".join(lines) + "\n", encoding="utf-8-sig")
        paths.append(path)
    stats = ReadStats()

    restaurants = list(read_csvs(paths, stats))

    assert [r.source_id for r in restaurants] == ["B0", "B1"]
    assert stats.read == 2
