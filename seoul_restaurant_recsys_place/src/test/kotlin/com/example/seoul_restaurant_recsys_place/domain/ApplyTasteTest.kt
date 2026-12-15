package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals

class ApplyTasteTest {

    private fun place(id: Long, raw: String) = PlaceSummary(id, "p$id", "KOREAN", 37.5, 127.0, 0, null, rawCategory = raw)

    private val sushi = "I20301"
    private val other = "I20101"

    private fun f(id: Long) = place(id, sushi)
    private fun o(id: Long) = place(id, other)

    @Test
    fun `최애가 충분하면 2대1로 번갈아 놓고 각 묶음의 순서는 유지한다`() {
        val ordered = (1L..30L).map { if (it % 3 == 0L) f(it) else o(it) } // 최애 10, 나머지 20
        val result = interleaveFavorites(ordered, setOf(sushi))

        assertEquals(listOf(3L, 6L, 1L, 9L, 12L, 2L, 15L, 18L, 4L), result.take(9).map { it.id })
        assertEquals(ordered.toSet(), result.toSet())
    }

    @Test
    fun `20개 중 최애가 충분하면 14개, 나머지 6개`() {
        val ordered = (1L..20L).map { o(it) } + (21L..60L).map { f(it) }
        val top = interleaveFavorites(ordered, setOf(sushi)).take(20)

        assertEquals(14, top.count { it.rawCategory == sushi })
        assertEquals(6, top.count { it.rawCategory != sushi })
    }

    @Test
    fun `최애가 3곳뿐이면 앞쪽에 놓고 나머지로 채운다`() {
        val ordered = (1L..10L).map { o(it) } + listOf(f(11), f(12), f(13))
        val result = interleaveFavorites(ordered, setOf(sushi))

        assertEquals(listOf(11L, 12L, 1L, 13L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 9L, 10L), result.map { it.id })
    }

    @Test
    fun `최애 소분류가 비어 있으면 그대로`() {
        val ordered = listOf(o(1), f(2), o(3))
        assertEquals(ordered, interleaveFavorites(ordered, emptySet()))
    }

    @Test
    fun `취향이 없으면 순서도 strategy도 그대로`() {
        val ordered = listOf(o(1), f(2))
        for (strategy in listOf(RankingStrategy.ALS, RankingStrategy.POPULARITY)) {
            assertEquals(strategy to ordered, applyTaste(strategy, ordered, Taste.NONE))
        }
    }

    @Test
    fun `인기순에 최애를 반영하면 preference, als 바탕이면 als`() {
        val ordered = listOf(o(1), f(2), o(3))
        val taste = Taste(favoriteRawCategories = setOf(sushi))

        assertEquals(RankingStrategy.PREFERENCE to listOf(f(2), o(1), o(3)), applyTaste(RankingStrategy.POPULARITY, ordered, taste))
        assertEquals(RankingStrategy.ALS to listOf(f(2), o(1), o(3)), applyTaste(RankingStrategy.ALS, ordered, taste))
    }

    @Test
    fun `화면에 최애가 하나도 없으면 popularity 그대로`() {
        val ordered = listOf(o(1), o(3))
        val taste = Taste(favoriteRawCategories = setOf(sushi))

        assertEquals(RankingStrategy.POPULARITY to ordered, applyTaste(RankingStrategy.POPULARITY, ordered, taste))
    }

    @Test
    fun `리뷰 5건부터는 최애를 쓰지 않고 4건까지는 쓴다`() {
        val preference = FoodPreference.of(listOf("SUSHI"), listOf("CAFE"))

        assertEquals(setOf(sushi), Taste.of(preference, reviewCount = 4).favoriteRawCategories)
        assertEquals(emptySet(), Taste.of(preference, reviewCount = 5).favoriteRawCategories)
        assertEquals(setOf("I21201"), Taste.of(preference, reviewCount = 5).dislikedRawCategories)
        assertEquals(Taste.NONE, Taste.of(null, reviewCount = 0))
    }
}
