"""상권업종소분류코드 → place.category 코드 매핑 (스펙: data-semas-load.md)."""

# 정확히 일치하는 코드가 접두사 규칙보다 우선한다 (I210xx 간이음식점은 업종이 제각각이라 개별 지정)
EXACT = {
    "I21003": "WESTERN",  # 피자
    "I21007": "SNACK",  # 김밥/만두/분식
    "I21002": "SNACK",  # 떡/한과
    "I21006": "CHICKEN",
    "I21004": "FASTFOOD",  # 버거
    "I21005": "FASTFOOD",  # 토스트/샌드위치/샐러드
    "I21201": "CAFE",
    "I21001": "CAFE",  # 빵/도넛
    "I21008": "CAFE",  # 아이스크림/빙수
    "I21099": "ETC",
}

PREFIX = {
    "I201": "KOREAN",
    "I202": "CHINESE",
    "I203": "JAPANESE",
    "I204": "WESTERN",
    "I205": "ASIAN",
    "I206": "ETC",
    "I207": "ETC",
    "I211": "PUB",
}


def category_for(small_code: str) -> str | None:
    """매핑 표에 없는 코드는 None을 반환한다 (호출자가 ETC와 경고로 처리)."""
    if small_code in EXACT:
        return EXACT[small_code]
    if len(small_code) == 6 or len(small_code) == 5:
        return PREFIX.get(small_code[:4])
    return None
