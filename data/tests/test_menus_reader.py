import csv

from menus.reader import Menu, clean_menus, parse_price, read_restaurants

COLUMNS = ["메뉴(ID)", "메뉴명", "메뉴가격", "지역명", "식당(ID)", "식당명", "지점명"]


def write(path, rows):
    with open(path, "w", encoding="utf-8-sig", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(COLUMNS)
        writer.writerows(rows)
    return path


def test_gu_comes_from_the_english_file_when_korean_is_empty(tmp_path):
    korean = write(
        tmp_path / "ko.csv",
        [
            ["1", "굴밥", "9000", "", "10", "통영굴밥", ""],
            ["2", "라떼", "5000", "", "11", "스타벅스", "문정로데오점"],
            ["3", "굴전", "0", "", "10", "통영굴밥", ""],
        ],
    )
    english = write(
        tmp_path / "en.csv",
        [
            ["1", "Oyster rice", "9000", "Jongno-gu", "10", "Tongyeong", ""],
            ["2", "Latte", "5000", "Songpa-gu", "11", "Starbucks", "Munjeong"],
        ],
    )

    first, second = read_restaurants(korean, english)

    assert (first.gu, first.name, first.branch) == ("종로구", "통영굴밥", "")
    assert first.menus == [Menu("1", "굴밥", 9000), Menu("3", "굴전", None)]
    assert (second.gu, second.name, second.branch) == (
        "송파구",
        "스타벅스",
        "문정로데오점",
    )


def test_restaurant_missing_from_the_english_file_has_no_gu(tmp_path):
    korean = write(
        tmp_path / "ko.csv", [["1", "굴밥", "9000", "", "10", "통영굴밥", ""]]
    )
    english = write(tmp_path / "en.csv", [])

    assert [r.gu for r in read_restaurants(korean, english)] == [None]


def test_price_outside_500_to_300000_is_none():
    prices = ["0", "300", "499", "500", "9000", "300000", "300001", "5000000", "", "x"]

    assert [parse_price(p) for p in prices] == [
        None,
        None,
        None,
        500,
        9000,
        300000,
        None,
        None,
        None,
        None,
    ]


def test_drops_empty_size_number_too_long_and_duplicate_names_but_keeps_soju():
    names = ["", " ", "대", "중", "소", "특", "특대", "1000", "1,000", "소주", "굴밥"]
    names += ["굴밥 ", "가" * 201]

    kept = clean_menus([Menu(str(i), name, None) for i, name in enumerate(names)])

    assert [m.name for m in kept] == ["소주", "굴밥"]
