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


# 추천에 맞지 않아 적재하지 않는 소분류 (spec/features/user-onboarding.md "추천에서 빼는 업종").
# 다시 적재하면 폐업 처리 규칙으로 기존 행이 is_active=false 가 된다
EXCLUDED = {
    "I21101",  # 일반 유흥주점
    "I21102",  # 무도 유흥주점
    "I20701",  # 구내식당
}


def is_excluded(small_code: str) -> bool:
    return small_code in EXCLUDED
