package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FoodCatalogTest {

    @Test
    fun `종류 8개에 음식 32개, 코드는 서로 다르다`() {
        val types = FoodCatalog.groups.flatMap { it.types }

        assertEquals(listOf("한식", "중식", "일식", "양식", "아시안", "간편식", "카페/디저트", "술집"), FoodCatalog.groups.map { it.name })
        assertEquals(32, types.size)
        assertEquals(32, types.map { it.code }.toSet().size)
    }

    @Test
    fun `소분류코드는 스펙 표와 같고 한 음식에만 속한다`() {
        val raw = FoodCatalog.groups.flatMap { it.types }.flatMap { it.rawCategories }

        assertEquals(raw.size, raw.toSet().size)
        assertEquals(setOf("I20112", "I20113"), FoodCatalog.find("SEAFOOD")!!.rawCategories)
        assertEquals(setOf("I20301"), FoodCatalog.find("SUSHI")!!.rawCategories)
        assertEquals(setOf("I21201"), FoodCatalog.find("CAFE")!!.rawCategories)
        assertEquals(setOf("I21001"), FoodCatalog.find("BAKERY")!!.rawCategories)
        assertEquals(setOf("I21003"), FoodCatalog.find("PIZZA")!!.rawCategories)
        // 유흥주점·구내식당·기타는 고를 수 없다
        assertTrue(raw.none { it in setOf("I21101", "I21102", "I20701", "I20199", "I21099") })
    }

    @Test
    fun `처음 보여 줄 12개는 스펙 순서`() {
        val names = FoodCatalog.featured.map { FoodCatalog.find(it)!!.name }

        assertEquals(
            listOf(
                "돼지고기", "회", "초밥/사시미", "국수/칼국수", "국/찌개", "치킨",
                "중국집", "마라탕/훠궈", "파스타/스테이크", "피자", "버거", "카페",
            ),
            names,
        )
    }

    @Test
    fun `모르는 코드는 null, 코드 목록의 소분류코드를 모은다`() {
        assertNull(FoodCatalog.find("NOPE"))
        assertEquals(setOf("I20301", "I20112", "I20113"), FoodCatalog.rawCategoriesOf(listOf("SUSHI", "SEAFOOD")))
        assertEquals(emptySet(), FoodCatalog.rawCategoriesOf(emptyList()))
    }
}
