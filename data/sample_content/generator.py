"""가짜 사용자·공개 리스트·좋아요를 만든다. 순수 함수라 DB 없이 테스트한다.

같은 seed와 같은 음식점 집합이면 결과가 항상 같다.
"""

import random
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

KST = timezone(timedelta(hours=9))
START = datetime(2026, 1, 1, tzinfo=KST)
END = datetime(2026, 12, 27, tzinfo=KST)  # 이 시각보다 이른 값만 만든다

MIN_PLACES = 5
MAX_PLACES = 15
LIKES_PER_LIST = 10
MAX_NAME_LENGTH = 20
ITEM_SPREAD = timedelta(days=14)


@dataclass(frozen=True)
class District:
    name: str  # 리스트 이름에 쓰는 동네 이름
    gu: str
    lng: float
    lat: float


# 서울 25개 구마다 한 곳
DISTRICTS = (
    District("익선동", "종로구", 126.9900, 37.5743),
    District("을지로", "중구", 126.9910, 37.5663),
    District("이태원", "용산구", 126.9946, 37.5345),
    District("성수동", "성동구", 127.0557, 37.5446),
    District("건대", "광진구", 127.0692, 37.5404),
    District("회기", "동대문구", 127.0574, 37.5894),
    District("상봉", "중랑구", 127.0852, 37.5966),
    District("성신여대", "성북구", 127.0167, 37.5928),
    District("수유", "강북구", 127.0257, 37.6380),
    District("창동", "도봉구", 127.0477, 37.6531),
    District("공릉", "노원구", 127.0730, 37.6256),
    District("연신내", "은평구", 126.9210, 37.6190),
    District("신촌", "서대문구", 126.9368, 37.5559),
    District("연남동", "마포구", 126.9256, 37.5622),
    District("목동", "양천구", 126.8750, 37.5265),
    District("마곡", "강서구", 126.8254, 37.5602),
    District("신도림", "구로구", 126.8912, 37.5088),
    District("가산", "금천구", 126.8826, 37.4816),
    District("문래", "영등포구", 126.8950, 37.5179),
    District("노량진", "동작구", 126.9425, 37.5131),
    District("샤로수길", "관악구", 126.9527, 37.4794),
    District("서래마을", "서초구", 126.9977, 37.4979),
    District("가로수길", "강남구", 127.0230, 37.5203),
    District("송리단길", "송파구", 127.1080, 37.5104),
    District("천호", "강동구", 127.1236, 37.5386),
)


@dataclass(frozen=True)
class Theme:
    title: str
    emoji: str
    categories: tuple[str, ...]  # 비면 모든 업종


THEMES = (
    Theme("카페 투어", "☕", ("CAFE",)),
    Theme("노포 모음", "🍲", ("KOREAN",)),
    Theme("술 한잔", "🍻", ("PUB",)),
    Theme("혼밥 맛집", "🍚", ("KOREAN", "SNACK", "JAPANESE", "CHINESE", "FASTFOOD")),
    Theme("데이트 코스", "💕", ("WESTERN", "CAFE", "JAPANESE")),
    Theme("분식 탐방", "🍢", ("SNACK",)),
    Theme("치킨 지도", "🍗", ("CHICKEN",)),
    Theme("초밥 일식", "🍣", ("JAPANESE",)),
    Theme("중식 맛집", "🥟", ("CHINESE",)),
    Theme("파스타 양식", "🍝", ("WESTERN",)),
    Theme("아시안 투어", "🍜", ("ASIAN",)),
    Theme("점심 맛집", "🍱", ("KOREAN", "CHINESE", "JAPANESE", "SNACK")),
    Theme("회식 장소", "🥩", ("KOREAN", "PUB")),
    Theme("야식 리스트", "🌙", ("CHICKEN", "PUB", "SNACK", "FASTFOOD")),
    Theme("주말 브런치", "🥐", ("CAFE", "WESTERN")),
    Theme("버거 투어", "🍔", ("FASTFOOD",)),
    Theme("친구랑 가기", "👯", ()),
    Theme("부모님과 함께", "🏠", ("KOREAN", "CHINESE")),
    Theme("단골집", "⭐", ()),
    Theme("또 가고 싶은 곳", "📌", ()),
)

# auth 닉네임 생성기(app/domain/nickname.py)와 같은 낱말. 2~12자 규칙을 지킨다
_ADJECTIVES = (
    "배고픈", "졸린", "신난", "용감한", "느긋한", "다정한", "수줍은", "씩씩한",
    "똑똑한", "행복한", "엉뚱한", "부지런한", "포근한", "날쌘", "명랑한", "든든한",
    "상냥한", "재빠른", "튼튼한", "귀여운",
)  # fmt: skip
_ANIMALS = (
    "고양이", "강아지", "다람쥐", "판다", "수달", "펭귄", "여우", "토끼",
    "부엉이", "고래", "햄스터", "코알라", "너구리", "곰", "사자", "호랑이",
    "오리", "거북이", "기린", "알파카",
)  # fmt: skip
_MAX_NUMBER = 999


@dataclass(frozen=True)
class Place:
    id: int
    category: str


@dataclass(frozen=True)
class FakeUser:
    nickname: str
    created_at: datetime


@dataclass(frozen=True)
class Item:
    restaurant_id: int
    added_at: datetime


@dataclass(frozen=True)
class FakeList:
    owner: int  # users 의 위치
    district: str
    theme: Theme
    name: str
    emoji: str
    created_at: datetime
    items: tuple[Item, ...]


@dataclass(frozen=True)
class Like:
    list_index: int
    user: int
    created_at: datetime


@dataclass(frozen=True)
class Dataset:
    users: tuple[FakeUser, ...]
    lists: tuple[FakeList, ...]
    likes: tuple[Like, ...]
    skipped_districts: list[str]


def generate(
    places: dict[str, list[Place]],
    users: int,
    lists: int,
    seed: int,
    taken_nicknames: frozenset[str] = frozenset(),
) -> Dataset:
    """places: 동네 이름 → 그 동네 활성 음식점 (id 순). 음식점이 5곳보다 적은 동네는 건너뛴다."""
    rng = random.Random(seed)
    usable = [d for d in DISTRICTS if len(places.get(d.name, ())) >= MIN_PLACES]
    skipped = [d.name for d in DISTRICTS if d not in usable]
    if not usable:
        raise ValueError("음식점이 5곳 이상인 동네가 없습니다.")

    nicknames = _nicknames(rng, users, taken_nicknames)
    owners = _owners(rng, users, lists)
    districts = _spread(rng, usable, lists)
    created = sorted(
        _random_time(rng, START, END - timedelta(days=1)) for _ in range(lists)
    )
    rng.shuffle(created)

    first_list = {}
    for owner, at in zip(owners, created, strict=True):
        first_list[owner] = min(at, first_list.get(owner, at))
    user_rows = tuple(
        FakeUser(nicknames[i], _user_joined(rng, first_list.get(i)))
        for i in range(users)
    )

    used_names: set[tuple[int, str]] = set()
    list_rows = []
    for owner, district, at in zip(owners, districts, created, strict=True):
        theme = rng.choice(THEMES)
        name = _unique_name(f"{district.name} {theme.title}", owner, used_names)
        items = _pick_places(rng, places[district.name], theme, at)
        list_rows.append(
            FakeList(owner, district.name, theme, name, theme.emoji, at, items)
        )

    likes = _likes(rng, list_rows, user_rows)
    return Dataset(user_rows, tuple(list_rows), likes, skipped)


def _random_time(rng: random.Random, low: datetime, high: datetime) -> datetime:
    """[low, high) 안의 초 단위 시각."""
    span = int((high - low).total_seconds())
    return low + timedelta(seconds=rng.randrange(max(span, 1)))


def _nicknames(rng: random.Random, count: int, taken: frozenset[str]) -> list[str]:
    capacity = len(_ADJECTIVES) * len(_ANIMALS) * _MAX_NUMBER
    if count > capacity // 2:
        raise ValueError(f"사용자는 {capacity // 2}명까지 만들 수 있습니다.")
    seen = {t.lower() for t in taken}
    result = []
    while len(result) < count:
        name = f"{rng.choice(_ADJECTIVES)} {rng.choice(_ANIMALS)} {rng.randint(1, _MAX_NUMBER)}"
        if name.lower() not in seen:
            seen.add(name.lower())
            result.append(name)
    return result


def _owners(rng: random.Random, users: int, lists: int) -> list[int]:
    """앞 users 개는 모든 사용자를 한 번씩, 나머지는 무작위로 고른다."""
    owners = list(range(min(users, lists))) + [
        rng.randrange(users) for _ in range(lists - users)
    ]
    rng.shuffle(owners)
    return owners


def _spread(
    rng: random.Random, districts: list[District], count: int
) -> list[District]:
    """동네마다 개수 차이가 1 이하가 되게 나눈다."""
    result = [districts[i % len(districts)] for i in range(count)]
    rng.shuffle(result)
    return result


def _user_joined(rng: random.Random, first_list: datetime | None) -> datetime:
    if first_list is None:
        return _random_time(rng, START, END - timedelta(days=1))
    earliest = max(START, first_list - timedelta(days=30))
    return (
        _random_time(rng, earliest, first_list) if earliest < first_list else first_list
    )


def _unique_name(base: str, owner: int, used: set[tuple[int, str]]) -> str:
    name, n = base, 2
    while (owner, name) in used:
        suffix = f" {n}"
        name = base[: MAX_NAME_LENGTH - len(suffix)] + suffix
        n += 1
    used.add((owner, name))
    return name[:MAX_NAME_LENGTH]


def _pick_places(
    rng: random.Random, pool: list[Place], theme: Theme, at: datetime
) -> tuple[Item, ...]:
    themed = (
        [p for p in pool if p.category in theme.categories]
        if theme.categories
        else pool
    )
    source = themed if len(themed) >= MIN_PLACES else pool
    chosen = rng.sample(source, min(rng.randint(MIN_PLACES, MAX_PLACES), len(source)))
    high = min(at + ITEM_SPREAD, END)
    return tuple(Item(p.id, _random_time(rng, at, high)) for p in chosen)


def _likes(
    rng: random.Random, lists: list[FakeList], users: tuple[FakeUser, ...]
) -> tuple[Like, ...]:
    """리스트별 좋아요 수를 파레토 가중치로 쏠리게 나눈다. 시각은 리스트·사용자 생성 이후다."""
    weights = [rng.paretovariate(1.3) for _ in lists]
    total = LIKES_PER_LIST * len(lists)
    scale = total / sum(weights)
    result = []
    for index, (fl, w) in enumerate(zip(lists, weights, strict=True)):
        want = min(round(w * scale), len(users) - 1)
        candidates = [u for u in range(len(users)) if u != fl.owner]
        for user in rng.sample(candidates, want):
            low = max(fl.created_at, users[user].created_at)
            if low < END:
                result.append(Like(index, user, _random_time(rng, low, END)))
    return tuple(result)
