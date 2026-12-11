package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals

class ApplyRankingTest {

    private fun place(id: Long) = PlaceSummary(id, "p$id", "KOREAN", 37.5, 127.0, 0, null)

    private val a = place(1)
    private val b = place(2)
    private val c = place(3)

    @Test
    fun `rankedIds 순서대로 후보를 놓는다`() {
        assertEquals(listOf(c, a, b), applyRanking(listOf(a, b, c), listOf(3, 1, 2)))
    }

    @Test
    fun `후보에 없는 ID는 무시하고 빠진 후보는 원래 순서로 뒤에 붙인다`() {
        assertEquals(listOf(c, a, b), applyRanking(listOf(a, b, c), listOf(3, 99)))
    }

    @Test
    fun `빈 rankedIds면 후보 순서 그대로`() {
        assertEquals(listOf(a, b, c), applyRanking(listOf(a, b, c), emptyList()))
    }

    @Test
    fun `같은 ID가 두 번 나와도 결과에는 한 번만 나온다`() {
        assertEquals(listOf(b, a, c), applyRanking(listOf(a, b, c), listOf(2, 1, 2, 1)))
    }

    @Test
    fun `두 후보 목록을 합치면 중복 없이 인기순, 동률은 id 순`() {
        fun p(id: Long, reviews: Int) = PlaceSummary(id, "p$id", "KOREAN", 37.5, 127.0, reviews, null)

        val merged = mergeByPopularity(listOf(p(1, 9), p(2, 5)), listOf(p(7, 6), p(2, 5), p(3, 5)))

        assertEquals(listOf(1L, 7L, 2L, 3L), merged.map { it.id })
    }
}
