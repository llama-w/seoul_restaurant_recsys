package com.example.seoul_restaurant_recsys_place.domain

/** 온보딩·내 정보에서 고르는 음식 버튼. [code]는 앱용 코드, [rawCategories]는 공공데이터 소분류코드. */
data class FoodType(val code: String, val name: String, val rawCategories: Set<String>)

data class FoodTypeGroup(val name: String, val types: List<FoodType>)

/** 음식 목록의 정본 (spec/features/user-onboarding.md "음식 목록"). */
object FoodCatalog {

    private fun type(code: String, name: String, vararg raw: String) = FoodType(code, name, raw.toSet())

    val groups: List<FoodTypeGroup> = listOf(
        FoodTypeGroup(
            "한식",
            listOf(
                type("KOREAN_SET_MEAL", "백반/한정식", "I20101"),
                type("STEW", "국/찌개", "I20102"),
                type("JOKBAL", "족발/보쌈", "I20103"),
                type("JEON", "전", "I20104"),
                type("NOODLE", "국수/칼국수", "I20105"),
                type("NAENGMYEON", "냉면", "I20106"),
                type("PORK", "돼지고기", "I20107"),
                type("BEEF", "소고기", "I20108"),
                type("GOPCHANG", "곱창", "I20109"),
                type("CHICKEN_DUCK", "닭/오리", "I20110"),
                type("RAW_FISH", "회", "I20111"),
                type("SEAFOOD", "해산물", "I20112", "I20113"),
            ),
        ),
        FoodTypeGroup("중식", listOf(type("CHINESE", "중국집", "I20201"), type("MALATANG", "마라탕/훠궈", "I20202"))),
        FoodTypeGroup(
            "일식",
            listOf(
                type("SUSHI", "초밥/사시미", "I20301"),
                type("DONKATSU", "돈가스/덮밥/카레", "I20302"),
                type("RAMEN", "라멘/우동", "I20303"),
            ),
        ),
        FoodTypeGroup(
            "양식",
            listOf(
                type("WESTERN", "경양식", "I20401"),
                type("PASTA_STEAK", "파스타/스테이크", "I20402"),
                type("PIZZA", "피자", "I21003"),
            ),
        ),
        FoodTypeGroup("아시안", listOf(type("VIETNAMESE", "베트남 음식", "I20501"), type("SOUTHEAST_ASIAN", "동남아 음식", "I20599"))),
        FoodTypeGroup(
            "간편식",
            listOf(
                type("BUNSIK", "김밥/분식", "I21007"),
                type("BURGER", "버거", "I21004"),
                type("SANDWICH_SALAD", "샌드위치/샐러드", "I21005"),
                type("CHICKEN", "치킨", "I21006"),
            ),
        ),
        FoodTypeGroup(
            "카페/디저트",
            listOf(
                type("CAFE", "카페", "I21201"),
                type("BAKERY", "빵/도넛", "I21001"),
                type("ICE_CREAM", "아이스크림/빙수", "I21008"),
                type("RICE_CAKE", "떡/한과", "I21002"),
            ),
        ),
        FoodTypeGroup("술집", listOf(type("BEER", "맥줏집", "I21103"), type("IZAKAYA", "요리주점", "I21104"))),
    )

    /** 처음 보여 줄 12개 (많이 찾는 순). */
    val featured: List<String> = listOf(
        "PORK", "RAW_FISH", "SUSHI", "NOODLE", "STEW", "CHICKEN",
        "CHINESE", "MALATANG", "PASTA_STEAK", "PIZZA", "BURGER", "CAFE",
    )

    private val byCode: Map<String, FoodType> = groups.flatMap { it.types }.associateBy { it.code }

    fun find(code: String): FoodType? = byCode[code]

    fun rawCategoriesOf(codes: Collection<String>): Set<String> =
        codes.mapNotNull { byCode[it] }.flatMap { it.rawCategories }.toSet()
}
