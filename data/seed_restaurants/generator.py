"""합성 음식점 생성기. DB를 모르는 순수 함수만 둔다."""

import random
from dataclasses import dataclass

SOURCE = "synthetic"

# (min_lng, min_lat, max_lng, max_lat): 서울 범위 근사. 행정구역 폴리곤이 아니므로 한강, 경기도 일부가 섞일 수 있다
SEOUL_BOUNDS = (126.76, 37.43, 127.18, 37.70)

BACKGROUND_RATIO = 0.10
INACTIVE_RATIO = 0.05


@dataclass(frozen=True)
class Hotspot:
    name: str
    lng: float
    lat: float
    weight: float
    sigma: float = 0.012  # 도(degree). 위도 기준 약 1.3km


HOTSPOTS = [
    Hotspot("강남", 127.0276, 37.4979, 10),
    Hotspot("홍대", 126.9237, 37.5563, 9),
    Hotspot("종로", 126.9910, 37.5704, 8),
    Hotspot("명동", 126.9850, 37.5636, 7),
    Hotspot("여의도", 126.9244, 37.5219, 6),
    Hotspot("성수", 127.0557, 37.5446, 6),
    Hotspot("건대", 127.0699, 37.5404, 6),
    Hotspot("잠실", 127.1000, 37.5133, 6),
    Hotspot("이태원", 126.9944, 37.5345, 5),
    Hotspot("신촌", 126.9368, 37.5559, 5),
    Hotspot("동대문", 127.0098, 37.5714, 5),
    Hotspot("왕십리", 127.0377, 37.5614, 4),
    Hotspot("영등포", 126.9078, 37.5157, 4),
    Hotspot("공덕", 126.9515, 37.5440, 4),
    Hotspot("신림", 126.9296, 37.4843, 4),
    Hotspot("구로", 126.8956, 37.4854, 4),
    Hotspot("송파", 127.1120, 37.4845, 3),
    Hotspot("노원", 127.0568, 37.6542, 3),
]

# 업종 코드: place의 Flyway V1 category 시드와 같아야 한다 (테스트가 검증)
CATEGORY_WEIGHTS = {
    "KOREAN": 30,
    "CAFE": 14,
    "PUB": 12,
    "CHICKEN": 8,
    "SNACK": 7,
    "JAPANESE": 7,
    "WESTERN": 6,
    "CHINESE": 6,
    "FASTFOOD": 5,
    "ASIAN": 3,
    "ETC": 5,
}
CATEGORY_CODES = list(CATEGORY_WEIGHTS)

CATEGORY_NOUNS = {
    "KOREAN": "한식당",
    "CAFE": "카페",
    "PUB": "주점",
    "CHICKEN": "치킨",
    "SNACK": "분식",
    "JAPANESE": "일식당",
    "WESTERN": "양식당",
    "CHINESE": "중식당",
    "FASTFOOD": "버거",
    "ASIAN": "아시안식당",
    "ETC": "식당",
}

ADJECTIVES = [
    "정든",
    "맛있는",
    "행복한",
    "오래된",
    "새로운",
    "작은",
    "큰",
    "푸른",
    "황금",
    "별빛",
    "고향",
    "아침",
    "저녁",
    "달콤한",
]

BACKGROUND_AREA = "서울"


@dataclass(frozen=True)
class Restaurant:
    source_id: str
    name: str
    category_code: str
    raw_category: str
    lng: float
    lat: float
    is_active: bool
    road_address: str | None = None
    jibun_address: str | None = None
    source: str = SOURCE


def _in_bounds(lng: float, lat: float) -> bool:
    min_lng, min_lat, max_lng, max_lat = SEOUL_BOUNDS
    return min_lng <= lng <= max_lng and min_lat <= lat <= max_lat


def _pick_point(rng: random.Random) -> tuple[str, float, float]:
    min_lng, min_lat, max_lng, max_lat = SEOUL_BOUNDS
    if rng.random() < BACKGROUND_RATIO:
        return (
            BACKGROUND_AREA,
            rng.uniform(min_lng, max_lng),
            rng.uniform(min_lat, max_lat),
        )
    while True:
        hotspot = rng.choices(HOTSPOTS, weights=[h.weight for h in HOTSPOTS])[0]
        lng = rng.gauss(hotspot.lng, hotspot.sigma)
        lat = rng.gauss(hotspot.lat, hotspot.sigma)
        if _in_bounds(lng, lat):
            return hotspot.name, lng, lat


def generate_restaurants(count: int, seed: int) -> list[Restaurant]:
    rng = random.Random(seed)
    codes = list(CATEGORY_WEIGHTS)
    weights = list(CATEGORY_WEIGHTS.values())
    restaurants = []
    for index in range(1, count + 1):
        area, lng, lat = _pick_point(rng)
        category = rng.choices(codes, weights=weights)[0]
        adjective = rng.choice(ADJECTIVES)
        restaurants.append(
            Restaurant(
                source_id=f"syn-{index:06d}",
                name=f"{area} {adjective} {CATEGORY_NOUNS[category]} {index}",
                category_code=category,
                raw_category=f"SYN_{category}",
                lng=lng,
                lat=lat,
                is_active=rng.random() >= INACTIVE_RATIO,
            )
        )
    return restaurants
