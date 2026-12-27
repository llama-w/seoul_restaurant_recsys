"""샘플 콘텐츠를 auth·place DB에 넣고 지운다.

가짜 사용자 명부는 auth.users.is_synthetic 이다. place 쪽 행은 그 id 로만 찾는다.
두 DB는 트랜잭션을 함께 묶을 수 없다. 그래서 순서를 정한다.
- 적재: auth 커밋 → place 커밋. place 가 실패하면 넣은 auth 행을 지운다
- 정리: place 커밋 → auth 커밋. auth 가 실패해도 다시 돌리면 이어서 지운다
"""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass

import psycopg

from sample_content.generator import DISTRICTS, Dataset, Place
from seed_restaurants.db import connection_url

log = logging.getLogger(__name__)

RADIUS_M = 1500
_BBOX_DEG = 0.02  # 반경 1.5km 를 덮는 대략의 사각형 (색인 사용)


@dataclass(frozen=True)
class Counts:
    users: int
    lists: int
    items: int
    likes: int


def connect() -> tuple[psycopg.Connection, psycopg.Connection]:
    auth = psycopg.connect(connection_url("AUTH_DB_URL", "auth"))
    place = psycopg.connect(connection_url("PLACE_DB_URL", "place"))
    return auth, place


def fetch_places(place: psycopg.Connection) -> dict[str, list[Place]]:
    """동네마다 반경 안 활성 음식점을 id 순으로 읽는다."""
    result = {}
    for d in DISTRICTS:
        rows = place.execute(
            """
            SELECT id, category_code FROM restaurant
            WHERE is_active
              AND geom && ST_Expand(ST_SetSRID(ST_MakePoint(%(lng)s, %(lat)s), 4326), %(bbox)s)
              AND ST_DWithin(geom::geography, ST_SetSRID(ST_MakePoint(%(lng)s, %(lat)s), 4326)::geography, %(r)s)
            ORDER BY id
            """,
            {"lng": d.lng, "lat": d.lat, "bbox": _BBOX_DEG, "r": RADIUS_M},
        ).fetchall()
        result[d.name] = [Place(rid, code) for rid, code in rows]
    place.rollback()
    return result


def taken_nicknames(auth: psycopg.Connection) -> frozenset[str]:
    """실제 사용자의 닉네임. 가짜 사용자는 다시 적재할 때 지우므로 넣지 않는다."""
    rows = auth.execute("SELECT nickname FROM users WHERE NOT is_synthetic").fetchall()
    auth.rollback()
    return frozenset(r[0] for r in rows)


@contextmanager
def _committed(conn: psycopg.Connection) -> Iterator[None]:
    """끝나면 커밋하고, 예외면 롤백한다.

    conn.transaction() 은 이미 열린 암묵 트랜잭션 안에서는 savepoint 만 만들고 커밋하지 않는다.
    그래서 여기서는 연결의 트랜잭션 전체를 직접 커밋한다.
    """
    try:
        yield
    except BaseException:
        conn.rollback()
        raise
    conn.commit()


def synthetic_ids(auth: psycopg.Connection) -> list[int]:
    rows = auth.execute(
        "SELECT id FROM users WHERE is_synthetic ORDER BY id"
    ).fetchall()
    auth.rollback()
    return [r[0] for r in rows]


def purge(auth: psycopg.Connection, place: psycopg.Connection) -> Counts | None:
    """가짜 사용자와 그 리스트·좋아요를 지운다. 없으면 None."""
    ids = synthetic_ids(auth)
    if not ids:
        return None
    with _committed(place):
        lists = place.execute(
            "SELECT count(*) FROM bookmark_folder WHERE user_id = ANY(%s)", (ids,)
        ).fetchone()[0]
        items = place.execute(
            "SELECT count(*) FROM bookmark_folder_item i JOIN bookmark_folder f ON f.id = i.folder_id "
            "WHERE f.user_id = ANY(%s)",
            (ids,),
        ).fetchone()[0]
        likes = place.execute(
            "DELETE FROM folder_like WHERE user_id = ANY(%s)", (ids,)
        ).rowcount
        place.execute("DELETE FROM folder_report WHERE user_id = ANY(%s)", (ids,))
        place.execute("DELETE FROM bookmark_folder WHERE user_id = ANY(%s)", (ids,))
    users = _delete_auth_users(auth, ids)
    return Counts(users, lists, items, likes)


def _delete_auth_users(auth: psycopg.Connection, ids: list[int]) -> int:
    """가짜 표시가 있는 행만 지운다. 실제 사용자 id 가 섞여 와도 지우지 않는다."""
    with _committed(auth):
        return auth.execute(
            "DELETE FROM users WHERE is_synthetic AND id = ANY(%s)", (ids,)
        ).rowcount


def load(auth: psycopg.Connection, place: psycopg.Connection, data: Dataset) -> Counts:
    """가짜 데이터 전체를 data 로 바꾼다."""
    purge(auth, place)
    user_ids = _insert_users(auth, data)
    try:
        with _committed(place):
            folder_ids = _insert_lists(place, data, user_ids)
            items = _insert_items(place, data, folder_ids)
            likes = _insert_likes(place, data, folder_ids, user_ids)
    except Exception:
        try:
            _delete_auth_users(auth, user_ids)
        except Exception:
            # 원래 오류를 가리지 않는다. 남은 가짜 사용자는 --purge 로 지운다
            log.exception("가짜 사용자 정리 실패. --purge 로 다시 지운다")
        raise
    return Counts(len(user_ids), len(folder_ids), items, likes)


def _insert_users(auth: psycopg.Connection, data: Dataset) -> list[int]:
    """data.users 순서대로 받은 id."""
    with _committed(auth):
        rows = auth.execute(
            """
            INSERT INTO users (nickname, is_synthetic, created_at)
            SELECT n, true, c FROM unnest(%s::text[], %s::timestamptz[]) AS t(n, c)
            RETURNING id, nickname
            """,
            ([u.nickname for u in data.users], [u.created_at for u in data.users]),
        ).fetchall()
    by_name = {name: uid for uid, name in rows}
    return [by_name[u.nickname] for u in data.users]


def _insert_lists(
    place: psycopg.Connection, data: Dataset, user_ids: list[int]
) -> list[int]:
    owners = [user_ids[fl.owner] for fl in data.lists]
    rows = place.execute(
        """
        INSERT INTO bookmark_folder (user_id, name, emoji, visibility, created_at, updated_at)
        SELECT u, n, e, 'PUBLIC', c, c FROM unnest(%s::bigint[], %s::text[], %s::text[], %s::timestamptz[]) AS t(u, n, e, c)
        RETURNING id, user_id, name
        """,
        (
            owners,
            [fl.name for fl in data.lists],
            [fl.emoji for fl in data.lists],
            [fl.created_at for fl in data.lists],
        ),
    ).fetchall()
    by_key = {(uid, name): fid for fid, uid, name in rows}
    return [
        by_key[(owner, fl.name)] for owner, fl in zip(owners, data.lists, strict=True)
    ]


def _insert_items(
    place: psycopg.Connection, data: Dataset, folder_ids: list[int]
) -> int:
    with place.cursor().copy(
        "COPY bookmark_folder_item (folder_id, restaurant_id, created_at) FROM STDIN"
    ) as copy:
        count = 0
        for fid, fl in zip(folder_ids, data.lists, strict=True):
            for item in fl.items:
                copy.write_row((fid, item.restaurant_id, item.added_at))
                count += 1
    return count


def _insert_likes(
    place: psycopg.Connection, data: Dataset, folder_ids: list[int], user_ids: list[int]
) -> int:
    with place.cursor().copy(
        "COPY folder_like (folder_id, user_id, created_at) FROM STDIN"
    ) as copy:
        for like in data.likes:
            copy.write_row(
                (folder_ids[like.list_index], user_ids[like.user], like.created_at)
            )
    return len(data.likes)
