"""출처 리포트. DB에서 센 수치를 Markdown 으로 쓴다.

비밀값, 접속 URL, 서버 주소는 넣지 않는다.
"""

from dataclasses import dataclass

import psycopg

from sample_content.generator import (
    DISTRICTS,
    LIKES_PER_LIST,
    MAX_PLACES,
    MIN_PLACES,
    THEMES,
)
from sample_content.loader import RADIUS_M, synthetic_ids

# 검증 SQL. 리포트에 그대로 싣고, collect 도 같은 쿼리로 센다
SQL_USERS = "SELECT count(*), min(id), max(id) FROM users WHERE is_synthetic"
SQL_LISTS = (
    "SELECT count(*) FROM bookmark_folder WHERE user_id BETWEEN :first_id AND :last_id"
)
SQL_ITEMS = (
    "SELECT count(*) FROM bookmark_folder_item i JOIN bookmark_folder f ON f.id = i.folder_id "
    "WHERE f.user_id BETWEEN :first_id AND :last_id"
)
SQL_LIKES = (
    "SELECT count(*) FROM folder_like WHERE user_id BETWEEN :first_id AND :last_id"
)
SQL_BY_DISTRICT = (
    "SELECT split_part(name, ' ', 1) AS district, count(*) FROM bookmark_folder "
    "WHERE user_id BETWEEN :first_id AND :last_id GROUP BY 1 ORDER BY 1"
)
SQL_BY_MONTH = (
    "SELECT to_char(created_at AT TIME ZONE 'Asia/Seoul', 'YYYY-MM') AS month, count(*) FROM bookmark_folder "
    "WHERE user_id BETWEEN :first_id AND :last_id GROUP BY 1 ORDER BY 1"
)
_SQL_PLACES_PER_LIST = """
SELECT min(n), percentile_disc(0.5) WITHIN GROUP (ORDER BY n), max(n) FROM (
    SELECT count(*) AS n FROM bookmark_folder_item i JOIN bookmark_folder f ON f.id = i.folder_id
    WHERE f.user_id BETWEEN %(first)s AND %(last)s GROUP BY f.id) t
"""
_SQL_LIKES_PER_LIST = """
SELECT min(n), percentile_disc(0.5) WITHIN GROUP (ORDER BY n), max(n) FROM (
    SELECT (SELECT count(*) FROM folder_like l WHERE l.folder_id = f.id) AS n
    FROM bookmark_folder f WHERE f.user_id BETWEEN %(first)s AND %(last)s) t
"""
_SQL_TOP_LISTS = """
SELECT f.name, f.emoji, count(l.user_id) AS likes FROM bookmark_folder f
LEFT JOIN folder_like l ON l.folder_id = f.id
WHERE f.user_id BETWEEN %(first)s AND %(last)s
GROUP BY f.id ORDER BY likes DESC, f.name LIMIT 10
"""


@dataclass(frozen=True)
class Meta:
    seed: int
    users: int
    lists: int
    commit: str
    ran_at: str
    skipped: tuple[str, ...] | list[str] = ()


@dataclass(frozen=True)
class Stats:
    users: int
    first_id: int
    last_id: int
    lists: int
    items: int
    likes: int
    lists_by_district: dict[str, int]
    lists_by_month: dict[str, int]
    places_per_list: tuple[int, int, int]
    likes_per_list: tuple[int, int, int]
    top_lists: list[tuple[str, str, int]]

    def counts(self) -> tuple[int, int, int, int]:
        return self.users, self.lists, self.items, self.likes


def _place_sql(sql: str) -> str:
    return sql.replace(":first_id", "%(first)s").replace(":last_id", "%(last)s")


def collect(auth: psycopg.Connection, place: psycopg.Connection) -> Stats:
    users, first, last = auth.execute(SQL_USERS).fetchone()
    auth.rollback()
    ids = synthetic_ids(auth)
    if ids and len(ids) != last - first + 1:
        raise RuntimeError(
            "가짜 사용자 id 가 이어지지 않아 범위 검증 SQL 을 쓸 수 없습니다."
        )
    p = {"first": first or 0, "last": last or -1}
    one = lambda sql: place.execute(_place_sql(sql), p).fetchone()[0]
    stats = Stats(
        users=users,
        first_id=first or 0,
        last_id=last or 0,
        lists=one(SQL_LISTS),
        items=one(SQL_ITEMS),
        likes=one(SQL_LIKES),
        lists_by_district=dict(
            place.execute(_place_sql(SQL_BY_DISTRICT), p).fetchall()
        ),
        lists_by_month=dict(place.execute(_place_sql(SQL_BY_MONTH), p).fetchall()),
        places_per_list=tuple(place.execute(_SQL_PLACES_PER_LIST, p).fetchone()),
        likes_per_list=tuple(place.execute(_SQL_LIKES_PER_LIST, p).fetchone()),
        top_lists=[tuple(r) for r in place.execute(_SQL_TOP_LISTS, p).fetchall()],
    )
    place.rollback()
    return stats


def _skipped(names) -> str:
    return f"{len(names)} ({', '.join(names)})" if names else "0"


def render(stats: Stats, meta: Meta) -> str:
    gu = {d.name: d.gu for d in DISTRICTS}
    lines = [
        "# 샘플 콘텐츠 출처 리포트",
        "",
        (
            "> 이 데이터는 **합성 데이터**다. 실제 사용자가 만든 리스트가 아니다. "
            "포트폴리오 시연을 위해 `data/sample_content`가 규칙으로 만들었다. "
            "생성 규칙은 [data-sample-content.md](../../spec/features/data-sample-content.md)에 있다."
        ),
        "",
        "## 실행 정보",
        "| 항목 | 값 |",
        "|---|---|",
        f"| 실행 시각 | {meta.ran_at} |",
        f"| 코드 커밋 | `{meta.commit}` |",
        f"| 인자 | `--seed {meta.seed} --users {meta.users} --lists {meta.lists}` |",
        f"| 가짜 사용자 id 범위 | {stats.first_id} ~ {stats.last_id} |",
        "",
        "## 생성 규칙",
        "- 가짜 사용자: `auth.users.is_synthetic = true`. 이메일·비밀번호·소셜 연결이 없어 로그인할 수 없다",
        f"- 동네: 서울 25개 구마다 한 곳, 중심 반경 {RADIUS_M:,}m 안 활성 음식점. 리스트를 동네에 고르게 나눈다",
        f"- 리스트: 동네 하나와 테마 하나({len(THEMES)}종)를 고르고, 테마 업종 가게 {MIN_PLACES}~{MAX_PLACES}곳을 담는다. 모두 공개",
        f"- 좋아요: 리스트당 평균 {LIKES_PER_LIST}개를 파레토 분포로 쏠리게 나눈다. 주인은 누르지 않는다",
        "- 날짜: 2026-01-01 ~ 2026-12-26 (KST)에 고르게. 담은 시각과 좋아요는 리스트 생성 이후",
        "- 같은 seed와 같은 음식점 집합이면 같은 데이터가 나온다 (테스트로 확인)",
        "",
        "## 건수",
        "| 항목 | 건수 |",
        "|---|---|",
        f"| 가짜 사용자 | {stats.users:,} |",
        f"| 리스트 | {stats.lists:,} |",
        f"| 담은 가게 | {stats.items:,} |",
        f"| 좋아요 | {stats.likes:,} |",
        f"| 건너뛴 동네 | {_skipped(meta.skipped)} |",
        "",
        "## 분포",
        f"- 리스트당 가게 수: 최소 {stats.places_per_list[0]}, 중앙값 {stats.places_per_list[1]}, 최대 {stats.places_per_list[2]}",
        f"- 리스트당 좋아요: 최소 {stats.likes_per_list[0]}, 중앙값 {stats.likes_per_list[1]}, 최대 {stats.likes_per_list[2]}",
        "",
        "### 구별 리스트 수",
        "| 구 | 동네 | 리스트 |",
        "|---|---|---|",
        *[
            f"| {gu.get(name, '-')} | {name} | {n:,} |"
            for name, n in stats.lists_by_district.items()
        ],
        "",
        "### 월별 리스트 생성 수",
        "| 월 | 리스트 |",
        "|---|---|",
        *[f"| {month} | {n:,} |" for month, n in stats.lists_by_month.items()],
        "",
        "### 좋아요 상위 10개 리스트",
        "| 리스트 | 좋아요 |",
        "|---|---|",
        *[f"| {emoji} {name} | {n:,} |" for name, emoji, n in stats.top_lists],
        "",
        "## 검증 SQL",
        (
            "운영 DB에서 아래를 실행하면 위 건수와 같아야 한다. "
            "`:first_id`, `:last_id`는 auth 쿼리 결과의 min, max 다."
        ),
        "",
        "```sql",
        "-- auth DB",
        f"{SQL_USERS};",
        "-- place DB",
        f"{SQL_LISTS};",
        f"{SQL_ITEMS};",
        f"{SQL_LIKES};",
        f"{SQL_BY_DISTRICT};",
        f"{SQL_BY_MONTH};",
        "```",
        "",
    ]
    return "\n".join(lines)
