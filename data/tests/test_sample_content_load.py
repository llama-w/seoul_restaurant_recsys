"""샘플 콘텐츠 적재·정리·리포트 (spec/features/data-sample-content.md 인수 조건 8~18).

place 스키마는 Flyway 마이그레이션 원본을 적용한다 (conftest.postgis_url).
auth 스키마는 Alembic 0001~0004 결과와 같은 모양을 AUTH_DDL 로 만든다.
"""

import ipaddress
import re
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit

import psycopg
import pytest

from sample_content import loader, report
from sample_content.__main__ import main, parse_args
from sample_content.generator import DISTRICTS, generate

AUTH_DDL = """
CREATE TABLE users (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email varchar(320) UNIQUE,
    password_hash varchar(255),
    is_synthetic boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    nickname varchar(12) NOT NULL,
    is_test boolean NOT NULL DEFAULT false,
    CONSTRAINT ck_users_email_lowercase CHECK (email = lower(email))
);
CREATE UNIQUE INDEX uq_users_nickname_lower ON users (lower(nickname));
CREATE TABLE user_identity (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    provider varchar(20) NOT NULL,
    provider_user_id varchar(64) NOT NULL
);
"""
CATEGORIES = [
    "KOREAN",
    "CAFE",
    "PUB",
    "CHICKEN",
    "SNACK",
    "JAPANESE",
    "WESTERN",
    "CHINESE",
    "FASTFOOD",
    "ASIAN",
    "ETC",
]


@pytest.fixture(scope="session")
def auth_base_url(postgis_url):
    with psycopg.connect(postgis_url, autocommit=True) as admin:
        admin.execute("CREATE DATABASE auth")
    url = urlunsplit(urlsplit(postgis_url)._replace(path="/auth"))
    with psycopg.connect(url, autocommit=True) as conn:
        conn.execute(AUTH_DDL)
    return url


@pytest.fixture
def dbs(postgis_url, auth_base_url):
    with psycopg.connect(postgis_url, autocommit=True) as place:
        place.execute(
            "TRUNCATE bookmark_folder, restaurant_stat, restaurant RESTART IDENTITY CASCADE"
        )
    with psycopg.connect(auth_base_url, autocommit=True) as auth:
        auth.execute("TRUNCATE users RESTART IDENTITY CASCADE")
    with psycopg.connect(auth_base_url) as auth, psycopg.connect(postgis_url) as place:
        yield auth, place


def add_restaurants(place, per_district=40, districts=DISTRICTS):
    with place.transaction():
        for d in districts:
            for i in range(per_district):
                place.execute(
                    "INSERT INTO restaurant (source, source_id, name, category_code, geom) "
                    "VALUES ('test', %s, %s, %s, ST_SetSRID(ST_MakePoint(%s, %s), 4326))",
                    (
                        f"{d.name}-{i}",
                        f"{d.name} 가게 {i}",
                        CATEGORIES[i % len(CATEGORIES)],
                        d.lng + i * 1e-4,
                        d.lat,
                    ),
                )
        # 반경 밖 가게는 고르지 않는다
        place.execute(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom) "
            "VALUES ('test', 'far', '먼 가게', 'KOREAN', ST_SetSRID(ST_MakePoint(127.5, 37.0), 4326))"
        )


def add_real_user(auth, place):
    with auth.transaction():
        uid = auth.execute(
            "INSERT INTO users (email, nickname) VALUES ('me@example.com', '배고픈 고양이 1') RETURNING id"
        ).fetchone()[0]
    with place.transaction():
        rid = place.execute("SELECT min(id) FROM restaurant").fetchone()[0]
        fid = place.execute(
            "INSERT INTO bookmark_folder (user_id, name, visibility) VALUES (%s, '내 리스트', 'PUBLIC') RETURNING id",
            (uid,),
        ).fetchone()[0]
        place.execute(
            "INSERT INTO bookmark_folder_item (folder_id, restaurant_id) VALUES (%s, %s)",
            (fid, rid),
        )
        place.execute(
            "INSERT INTO folder_like (folder_id, user_id) VALUES (%s, %s)", (fid, uid)
        )
    return uid, fid


def run_load(auth, place, users=60, lists=120, seed=3):
    places = loader.fetch_places(place)
    data = generate(
        places,
        users=users,
        lists=lists,
        seed=seed,
        taken_nicknames=loader.taken_nicknames(auth),
    )
    return data, loader.load(auth, place, data)


def scalar(conn, sql, *params):
    return conn.execute(sql, params).fetchone()[0]


def test_fetch_places_reads_active_places_inside_radius(dbs):
    _, place = dbs
    add_restaurants(place, per_district=6)
    with place.transaction():
        place.execute(
            "UPDATE restaurant SET is_active = false WHERE source_id = %s",
            (f"{DISTRICTS[0].name}-0",),
        )
    places = loader.fetch_places(place)
    own = lambda d: {
        r[0]
        for r in place.execute(
            "SELECT id FROM restaurant WHERE source_id LIKE %s", (f"{d.name}-%",)
        )
    }
    inactive = scalar(place, "SELECT id FROM restaurant WHERE NOT is_active")
    # 가까운 동네끼리는 반경이 겹치므로 자기 동네 가게가 모두 들어 있는지만 본다
    for d in DISTRICTS:
        assert own(d) - {inactive} <= {p.id for p in places[d.name]}
    found = {p.id for ps in places.values() for p in ps}
    assert inactive not in found
    assert (
        scalar(place, "SELECT id FROM restaurant WHERE source_id = 'far'") not in found
    )
    assert all(
        ids == sorted(ids) for ids in ([p.id for p in ps] for ps in places.values())
    )


def test_load_inserts_users_that_cannot_log_in(dbs):
    auth, place = dbs
    add_restaurants(place)
    _, counts = run_load(auth, place)
    assert counts.users == 60
    assert scalar(auth, "SELECT count(*) FROM users WHERE is_synthetic") == 60
    assert (
        scalar(
            auth,
            "SELECT count(*) FROM users WHERE is_synthetic AND (email IS NOT NULL OR password_hash IS NOT NULL)",
        )
        == 0
    )
    assert scalar(auth, "SELECT count(*) FROM user_identity") == 0


def test_loaded_lists_are_all_visible_as_public_lists(dbs):
    auth, place = dbs
    add_restaurants(place)
    data, counts = run_load(auth, place)
    visible = scalar(
        place,
        """SELECT count(*) FROM bookmark_folder f WHERE f.visibility = 'PUBLIC'
           AND EXISTS (SELECT 1 FROM bookmark_folder_item i JOIN restaurant r ON r.id = i.restaurant_id AND r.is_active
                       WHERE i.folder_id = f.id)""",
    )
    assert visible == counts.lists == 120
    assert (
        scalar(place, "SELECT count(*) FROM bookmark_folder_item")
        == counts.items
        == sum(len(fl.items) for fl in data.lists)
    )
    assert (
        scalar(place, "SELECT count(*) FROM folder_like")
        == counts.likes
        == len(data.likes)
    )
    owners = {
        r[0]
        for r in place.execute(
            "SELECT DISTINCT user_id FROM bookmark_folder"
        ).fetchall()
    }
    synthetic = {
        r[0] for r in auth.execute("SELECT id FROM users WHERE is_synthetic").fetchall()
    }
    assert owners == synthetic


def test_load_twice_gives_same_row_counts(dbs):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    first = report.collect(auth, place)
    run_load(auth, place)
    second = report.collect(auth, place)
    assert first.counts() == second.counts()


def test_purge_keeps_real_user_data(dbs):
    auth, place = dbs
    add_restaurants(place)
    uid, fid = add_real_user(auth, place)
    run_load(auth, place)
    # 실제 사용자가 가짜 리스트에 좋아요를 누른 경우
    fake_folder = scalar(
        place, "SELECT min(id) FROM bookmark_folder WHERE user_id <> %s", uid
    )
    with place.transaction():
        place.execute(
            "INSERT INTO folder_like (folder_id, user_id) VALUES (%s, %s)",
            (fake_folder, uid),
        )
    result = loader.purge(auth, place)
    assert result.users == 60
    assert scalar(auth, "SELECT count(*) FROM users") == 1
    assert scalar(place, "SELECT count(*) FROM bookmark_folder") == 1
    assert (
        scalar(
            place, "SELECT count(*) FROM bookmark_folder_item WHERE folder_id = %s", fid
        )
        == 1
    )
    assert scalar(place, "SELECT count(*) FROM folder_like") == 1
    assert (
        scalar(
            place,
            "SELECT count(*) FROM folder_like WHERE folder_id = %s AND user_id = %s",
            fid,
            uid,
        )
        == 1
    )


def test_purge_without_sample_data_changes_nothing(dbs):
    auth, place = dbs
    add_restaurants(place)
    add_real_user(auth, place)
    assert loader.purge(auth, place) is None
    assert scalar(auth, "SELECT count(*) FROM users") == 1
    assert scalar(place, "SELECT count(*) FROM bookmark_folder") == 1


def test_load_with_no_places_writes_nothing(dbs, auth_base_url, monkeypatch, capsys):
    auth, place = dbs
    monkeypatch.setattr(loader, "connect", lambda: (auth, place))
    assert main(["--users", "5", "--lists", "5"]) == 1
    assert "동네" in capsys.readouterr().err
    with psycopg.connect(auth_base_url) as fresh:
        assert scalar(fresh, "SELECT count(*) FROM users") == 0


def test_place_failure_leaves_no_fake_users(dbs, monkeypatch):
    auth, place = dbs
    add_restaurants(place)
    places = loader.fetch_places(place)
    data = generate(places, users=20, lists=30, seed=1)

    def boom(*args, **kwargs):
        raise psycopg.errors.CheckViolation("place 실패")

    monkeypatch.setattr(loader, "_insert_likes", boom)
    with pytest.raises(psycopg.errors.CheckViolation):
        loader.load(auth, place, data)
    assert scalar(auth, "SELECT count(*) FROM users") == 0
    assert scalar(place, "SELECT count(*) FROM bookmark_folder") == 0


def test_purge_with_load_flags_exits_2():
    with pytest.raises(SystemExit) as e:
        parse_args(["--purge", "--users", "10"])
    assert e.value.code == 2


def test_report_matches_database_counts(dbs):
    auth, place = dbs
    add_restaurants(place)
    _, counts = run_load(auth, place)
    stats = report.collect(auth, place)
    text = report.render(
        stats,
        report.Meta(
            seed=3, users=60, lists=120, commit="abc1234", ran_at="2026-12-27 10:00 KST"
        ),
    )
    assert stats.users == 60 and stats.lists == 120
    assert stats.items == counts.items and stats.likes == counts.likes
    assert sum(stats.lists_by_district.values()) == 120
    assert set(stats.lists_by_district) == {d.name for d in DISTRICTS}
    assert sum(stats.lists_by_month.values()) == 120
    assert f"| 리스트 | {120:,} |" in text
    assert "합성 데이터" in text
    assert "abc1234" in text


def test_report_has_no_secrets(dbs):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    text = report.render(
        report.collect(auth, place),
        report.Meta(3, 60, 120, "abc1234", "2026-12-27 10:00 KST"),
    )
    assert "postgres" not in text.lower()
    assert "password" not in text.lower()
    assert not re.search(r"\b\d{1,3}(\.\d{1,3}){3}\b", text)


def test_same_seed_gives_same_report(dbs):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    first = report.render(
        report.collect(auth, place), report.Meta(3, 60, 120, "a", "t1")
    )
    run_load(auth, place)
    second = report.render(
        report.collect(auth, place), report.Meta(3, 60, 120, "b", "t2")
    )
    strip = lambda s: [
        ln
        for ln in s.splitlines()
        if "커밋" not in ln and "실행 시각" not in ln and "id 범위" not in ln
    ]
    assert strip(first) == strip(second)


def test_purge_commits_even_when_a_read_left_a_transaction_open(
    dbs, postgis_url, auth_base_url
):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    scalar(place, "SELECT 1")  # 읽기가 암묵 트랜잭션을 연다
    scalar(auth, "SELECT 1")
    loader.purge(auth, place)
    with psycopg.connect(postgis_url) as p, psycopg.connect(auth_base_url) as a:
        assert scalar(p, "SELECT count(*) FROM bookmark_folder") == 0
        assert scalar(a, "SELECT count(*) FROM users") == 0


def test_load_commits_even_when_a_read_left_a_transaction_open(dbs, postgis_url):
    auth, place = dbs
    add_restaurants(place)
    places = loader.fetch_places(place)
    data = generate(places, users=20, lists=30, seed=1)
    scalar(place, "SELECT 1")
    scalar(auth, "SELECT 1")
    loader.load(auth, place, data)
    with psycopg.connect(postgis_url) as p:
        assert scalar(p, "SELECT count(*) FROM bookmark_folder") == 30


def test_purge_retries_after_auth_delete_failed(dbs, monkeypatch):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    real_delete = loader._delete_auth_users

    def boom(*args):
        raise psycopg.errors.QueryCanceled("auth 실패")

    monkeypatch.setattr(loader, "_delete_auth_users", boom)
    with pytest.raises(psycopg.errors.QueryCanceled):
        loader.purge(auth, place)
    assert scalar(place, "SELECT count(*) FROM bookmark_folder") == 0
    monkeypatch.setattr(loader, "_delete_auth_users", real_delete)
    assert loader.purge(auth, place).users == 60
    assert scalar(auth, "SELECT count(*) FROM users") == 0


def test_place_failure_raises_original_error_even_if_cleanup_fails(dbs, monkeypatch):
    auth, place = dbs
    add_restaurants(place)
    data = generate(loader.fetch_places(place), users=20, lists=30, seed=1)

    def place_boom(*args, **kwargs):
        raise psycopg.errors.CheckViolation("place 실패")

    def auth_boom(*args):
        raise psycopg.errors.QueryCanceled("정리 실패")

    monkeypatch.setattr(loader, "_insert_likes", place_boom)
    monkeypatch.setattr(loader, "_delete_auth_users", auth_boom)
    with pytest.raises(psycopg.errors.CheckViolation):
        loader.load(auth, place, data)


def test_report_shows_skipped_districts(dbs):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    meta = report.Meta(
        3, 60, 120, "abc1234", "2026-12-27 10:00 KST", skipped=["익선동", "을지로"]
    )
    text = report.render(report.collect(auth, place), meta)
    assert "| 건너뛴 동네 | 2 (익선동, 을지로) |" in text
    none = report.render(report.collect(auth, place), report.Meta(3, 60, 120, "a", "t"))
    assert "| 건너뛴 동네 | 0 |" in none


def leaks(text: str) -> list[str]:
    """URL, host:port, IPv4·IPv6 주소(압축형 포함)를 찾는다."""
    found = re.findall(r"\w+://\S+", text)
    found += re.findall(r"\b[a-z][a-z0-9.-]*:\d{2,5}\b", text, re.IGNORECASE)
    for token in re.findall(r"[0-9A-Fa-f:.]*[:.][0-9A-Fa-f:.]*", text):
        try:
            ipaddress.ip_address(token.strip(".:") if token.count(":") < 2 else token)
            found.append(token)
        except ValueError:
            pass
    return found


@pytest.mark.parametrize(
    "sample",
    [
        "::1",
        "2001:db8::1",
        "fe80::1%",
        "10.0.0.1",
        "db.internal:5432",
        "postgresql://u@h/x",
    ],
)
def test_leak_detector_catches_addresses(sample):
    assert leaks(f"값 {sample} 끝")


def test_leak_detector_ignores_times_and_numbers():
    assert leaks("2026-12-27 18:30 KST | 1,500m | 20,094 | 34 ~ 1033 | `b59ce98`") == []


def test_report_has_no_urls_hosts_or_ports(dbs):
    auth, place = dbs
    add_restaurants(place)
    run_load(auth, place)
    text = report.render(
        report.collect(auth, place),
        report.Meta(3, 60, 120, "abc1234", "2026-12-27 10:00 KST"),
    )
    assert leaks(text) == []


def test_committed_report_has_no_leaks():
    assert (
        leaks(
            (
                Path(__file__).resolve().parents[1] / "sample_content/REPORT.md"
            ).read_text()
        )
        == []
    )
