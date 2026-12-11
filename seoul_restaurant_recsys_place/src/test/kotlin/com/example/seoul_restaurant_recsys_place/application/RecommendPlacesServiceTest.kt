package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.application.service.RecommendPlacesService
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Ranking
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

class RecommendPlacesServiceTest {

    private val bbox = BoundingBox(126.9, 37.5, 127.1, 37.6)

    private fun place(id: Long) = PlaceSummary(id, "p$id", "KOREAN", 37.55, 127.0, 0, null)

    private class FakeQueryPort(
        private val result: List<PlaceSummary>,
        private val categories: Set<String> = setOf("KOREAN", "CAFE"),
    ) : PlaceQueryPort {
        var lastCategory: String? = "unset"
        var lastLimit: Int? = null
        var findCalls = 0
        override fun categoryExists(code: String) = code in categories
        override fun findActiveInBbox(bbox: BoundingBox, categoryCode: String?, limit: Int): List<PlaceSummary> {
            findCalls++
            lastCategory = categoryCode
            lastLimit = limit
            return result
        }
    }

    private class FakeRankingPort(private val ranking: Ranking? = null) : RankingPort {
        var calls = 0
        var lastUserId: Long? = null
        var lastIds: List<Long>? = null
        override fun rank(userId: Long, candidateIds: List<Long>): Ranking {
            calls++
            lastUserId = userId
            lastIds = candidateIds
            return ranking ?: Ranking(RankingStrategy.POPULARITY, candidateIds)
        }
    }

    private fun service(query: FakeQueryPort, ranking: FakeRankingPort, candidateLimit: Int = 5000) =
        RecommendPlacesService(query, ranking, candidateLimit)

    @Test
    fun `X-User-Id가 없으면 RankingPort를 호출하지 않고 인기순 그대로 popularity`() {
        val ranking = FakeRankingPort()
        val result = service(FakeQueryPort(listOf(place(1), place(2), place(3))), ranking)
            .recommend(RecommendPlacesQuery(bbox, 50, null))

        assertEquals(0, ranking.calls)
        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals(listOf(1L, 2L, 3L), result.items.map { it.id })
    }

    @Test
    fun `후보가 0개면 RankingPort를 호출하지 않고 빈 결과 popularity`() {
        val ranking = FakeRankingPort()
        val result = service(FakeQueryPort(emptyList()), ranking).recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(0, ranking.calls)
        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals(emptyList(), result.items)
    }

    @Test
    fun `PlaceQueryPort를 category null, limit 5000으로 호출하고 후보 ID를 인기순 그대로 넘긴다`() {
        val query = FakeQueryPort(listOf(place(5), place(3), place(9)))
        val ranking = FakeRankingPort()
        service(query, ranking).recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertNull(query.lastCategory)
        assertEquals(5000, query.lastLimit)
        assertEquals(7L, ranking.lastUserId)
        assertEquals(listOf(5L, 3L, 9L), ranking.lastIds)
    }

    @Test
    fun `RankingPort 결과 순서로 재배열하고 strategy는 als`() {
        val ranking = FakeRankingPort(Ranking(RankingStrategy.ALS, listOf(3, 1, 2)))
        val result = service(FakeQueryPort(listOf(place(1), place(2), place(3))), ranking)
            .recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(RankingStrategy.ALS, result.strategy)
        assertEquals(listOf(3L, 1L, 2L), result.items.map { it.id })
    }

    @Test
    fun `후보 300개에 limit 50이면 재배열 뒤 앞 50개만 반환한다`() {
        val candidates = (1L..300L).map(::place)
        val ranking = FakeRankingPort(Ranking(RankingStrategy.ALS, (1L..300L).reversed().toList()))
        val result = service(FakeQueryPort(candidates), ranking).recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(50, result.items.size)
        assertEquals(300L, result.items.first().id)
    }

    @Test
    fun `비로그인도 limit만큼만 반환한다`() {
        val candidates = (1L..300L).map(::place)
        val result = service(FakeQueryPort(candidates), FakeRankingPort()).recommend(RecommendPlacesQuery(bbox, 50, null))

        assertEquals(50, result.items.size)
    }

    @Test
    fun `candidate-limit 설정이 PlaceQueryPort limit이 된다`() {
        val query = FakeQueryPort(listOf(place(1)))
        service(query, FakeRankingPort(), candidateLimit = 2).recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(2, query.lastLimit)
    }

    @Test
    fun `limit은 1~200이어야 한다`() {
        assertFailsWith<InvalidLimitException> { RecommendPlacesQuery(bbox, 0, null) }
        assertFailsWith<InvalidLimitException> { RecommendPlacesQuery(bbox, 201, null) }
    }

    @Test
    fun `category를 주면 후보 조회에 그 업종을 넘기고 recommend에 그 후보만 넘긴다`() {
        val query = FakeQueryPort(listOf(place(4), place(8)))
        val ranking = FakeRankingPort(Ranking(RankingStrategy.ALS, listOf(8, 4)))
        val result = service(query, ranking).recommend(RecommendPlacesQuery(bbox, 50, 7, "CAFE"))

        assertEquals("CAFE", query.lastCategory)
        assertEquals(5000, query.lastLimit)
        assertEquals(listOf(4L, 8L), ranking.lastIds)
        assertEquals(RankingStrategy.ALS, result.strategy)
        assertEquals(listOf(8L, 4L), result.items.map { it.id })
    }

    @Test
    fun `category를 줘도 비로그인이면 popularity`() {
        val ranking = FakeRankingPort()
        val result = service(FakeQueryPort(listOf(place(4))), ranking).recommend(RecommendPlacesQuery(bbox, 50, null, "CAFE"))

        assertEquals(0, ranking.calls)
        assertEquals(RankingStrategy.POPULARITY, result.strategy)
    }

    @Test
    fun `없는 category나 빈 값이면 UnknownCategoryException이고 후보 조회와 recommend를 하지 않는다`() {
        listOf("NOPE", "").forEach { code ->
            val query = FakeQueryPort(listOf(place(1)))
            val ranking = FakeRankingPort()
            assertFailsWith<UnknownCategoryException> {
                service(query, ranking).recommend(RecommendPlacesQuery(bbox, 50, 7, code))
            }
            assertEquals(0, query.findCalls)
            assertEquals(0, ranking.calls)
        }
    }

    @Test
    fun `그 업종 후보가 없으면 recommend를 호출하지 않고 빈 결과`() {
        val ranking = FakeRankingPort()
        val result = service(FakeQueryPort(emptyList()), ranking).recommend(RecommendPlacesQuery(bbox, 50, 7, "CAFE"))

        assertEquals(0, ranking.calls)
        assertEquals(emptyList(), result.items)
    }
}
