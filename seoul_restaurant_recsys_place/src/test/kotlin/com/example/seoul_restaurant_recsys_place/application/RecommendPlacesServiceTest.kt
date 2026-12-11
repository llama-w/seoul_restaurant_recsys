package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.StoredTaste
import com.example.seoul_restaurant_recsys_place.application.port.out.TasteSignals
import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.application.service.RecommendPlacesService
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.FoodPreference
import com.example.seoul_restaurant_recsys_place.domain.MyBookmark
import com.example.seoul_restaurant_recsys_place.domain.MyReview
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Ranking
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.RecommendEngine
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 위쪽은 engine=als(기존 동작), 아래 "engine=taste" 절은 취향 + 거리 추천 (place-taste-recommend.md). */
class RecommendPlacesServiceTest {

    private val bbox = BoundingBox(126.9, 37.5, 127.1, 37.6)

    private fun place(id: Long) = PlaceSummary(id, "p$id", "KOREAN", 37.55, 127.0, 0, null)

    /** SQL 처럼 소분류 조건을 적용하고 limit 만큼 자른다 (result 는 인기순이라고 본다). */
    private class FakeQueryPort(
        private val result: List<PlaceSummary>,
        private val categories: Set<String> = setOf("KOREAN", "CAFE"),
    ) : PlaceQueryPort {
        var lastCategory: String? = "unset"
        var lastLimit: Int? = null
        var findCalls = 0
        val calls = mutableListOf<Triple<Int, Set<String>, Set<String>?>>()
        val nearCenterFlags = mutableListOf<Boolean>()
        val spreadFlags = mutableListOf<Boolean>()
        override fun categoryExists(code: String) = code in categories
        override fun findActiveInBbox(
            bbox: BoundingBox,
            categoryCode: String?,
            limit: Int,
            excludedRawCategories: Set<String>,
            onlyRawCategories: Set<String>?,
            nearCenterFirst: Boolean,
            spreadOverGrid: Boolean,
        ): List<PlaceSummary> {
            findCalls++
            spreadFlags += spreadOverGrid
            lastCategory = categoryCode
            lastLimit = limit
            calls += Triple(limit, excludedRawCategories, onlyRawCategories)
            nearCenterFlags += nearCenterFirst
            return result
                .filter { it.rawCategory !in excludedRawCategories }
                .filter { onlyRawCategories == null || it.rawCategory in onlyRawCategories }
                .take(limit)
        }
    }

    private class FakePreferencePort(
        private val preference: FoodPreference? = null,
        private val reviewCount: Int = 0,
        private val error: RuntimeException? = null,
        private val reviews: List<MyReview> = emptyList(),
        private val bookmarks: List<MyBookmark> = emptyList(),
    ) : FoodPreferencePort {
        var lastUpTo: Int? = null
        var tasteCalls = 0
        var signalCalls = 0
        override fun find(userId: Long): FoodPreference? = preference
        override fun save(userId: Long, preference: FoodPreference) = Unit
        override fun findWithReviewCount(userId: Long, reviewCountUpTo: Int): StoredTaste {
            tasteCalls++
            lastUpTo = reviewCountUpTo
            error?.let { throw it }
            return StoredTaste(preference, minOf(reviewCount, reviewCountUpTo))
        }
        override fun findTasteSignals(userId: Long): TasteSignals {
            signalCalls++
            error?.let { throw it }
            return TasteSignals(preference, reviews, bookmarks)
        }
    }

    private class FakeRankingPort(private val ranking: Ranking? = null, private val down: Boolean = false) : RankingPort {
        var calls = 0
        var lastUserId: Long? = null
        var lastIds: List<Long>? = null
        override fun rank(userId: Long, candidateIds: List<Long>): Ranking {
            calls++
            check(!down) { "recommend down" }
            lastUserId = userId
            lastIds = candidateIds
            return ranking ?: Ranking(RankingStrategy.POPULARITY, candidateIds)
        }
    }

    private fun service(
        query: FakeQueryPort,
        ranking: FakeRankingPort,
        candidateLimit: Int = 5000,
        preferences: FakePreferencePort = FakePreferencePort(),
        engine: RecommendEngine = RecommendEngine.ALS,
    ) = RecommendPlacesService(query, ranking, candidateLimit, preferences, engine)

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

    // ---- 취향 반영 (spec/features/user-onboarding.md)

    private val sushi = "I20301"
    private val cafe = "I21201"
    private val bakery = "I21001"

    private fun place(id: Long, raw: String, reviews: Int = 0) =
        PlaceSummary(id, "p$id", "KOREAN", 37.55, 127.0, reviews, null, rawCategory = raw)

    /** 인기순(리뷰 많은 순): 한식 1..20 다음 초밥 21..60 */
    private val manySushi = (1L..20L).map { place(it, "I20101", 1000 - it.toInt()) } +
        (21L..60L).map { place(it, sushi, 1000 - it.toInt()) }

    @Test
    fun `최애 SUSHI, 리뷰 0건이면 20개 중 초밥 14개, 나머지 6개이고 preference`() {
        val result = service(FakeQueryPort(manySushi), FakeRankingPort(), preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), emptyList())))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(RankingStrategy.PREFERENCE, result.strategy)
        assertEquals(14, result.items.count { it.rawCategory == sushi })
        assertEquals(listOf(21L, 22L, 1L, 23L, 24L, 2L), result.items.take(6).map { it.id })
    }

    @Test
    fun `초밥집이 3곳뿐이면 앞쪽에 놓고 나머지로 채운다`() {
        val candidates = (1L..30L).map { place(it, "I20101") } + listOf(place(31, sushi), place(32, sushi), place(33, sushi))
        val result = service(FakeQueryPort(candidates), FakeRankingPort(), preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), emptyList())))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(listOf(31L, 32L, 1L, 33L, 2L, 3L), result.items.take(6).map { it.id })
        assertEquals(20, result.items.size)
    }

    @Test
    fun `리뷰 4건이면 2대1을 쓰고 5건이면 쓰지 않는다`() {
        val liked = FoodPreference(listOf("SUSHI"), emptyList())
        val four = service(FakeQueryPort(manySushi), FakeRankingPort(), preferences = FakePreferencePort(liked, reviewCount = 4))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))
        val fivePreferences = FakePreferencePort(liked, reviewCount = 5)
        val five = service(FakeQueryPort(manySushi), FakeRankingPort(), preferences = fivePreferences)
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(RankingStrategy.PREFERENCE, four.strategy)
        assertEquals(RankingStrategy.POPULARITY, five.strategy)
        assertEquals((1L..20L).toList(), five.items.map { it.id })
        assertEquals(5, fivePreferences.lastUpTo)
    }

    @Test
    fun `als 바탕이면 최애를 섞어도 strategy는 als`() {
        val ranking = FakeRankingPort(Ranking(RankingStrategy.ALS, manySushi.map { it.id }.reversed()))
        val result = service(FakeQueryPort(manySushi), ranking, preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), emptyList())))
            .recommend(RecommendPlacesQuery(bbox, 9, 7))

        assertEquals(RankingStrategy.ALS, result.strategy)
        assertEquals(listOf(60L, 59L, 20L, 58L, 57L, 19L), result.items.take(6).map { it.id })
    }

    @Test
    fun `후보 상한 밖의 초밥집도 따로 불러와 섞는다`() {
        val query = FakeQueryPort(manySushi)
        val result = service(query, FakeRankingPort(), candidateLimit = 3, preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), emptyList())))
            .recommend(RecommendPlacesQuery(bbox, 6, 7))

        assertEquals(listOf<Triple<Int, Set<String>, Set<String>?>>(Triple(3, emptySet(), null), Triple(6, emptySet(), setOf(sushi))), query.calls)
        assertEquals(listOf(21L, 22L, 1L, 23L, 24L, 2L), result.items.map { it.id })
    }

    @Test
    fun `싫어하는 CAFE는 후보 조회에서 빼고 빵집은 남긴다`() {
        val candidates = listOf(place(1, cafe), place(2, bakery), place(3, cafe), place(4, "I20101"))
        val query = FakeQueryPort(candidates)
        val ranking = FakeRankingPort()
        val result = service(query, ranking, preferences = FakePreferencePort(FoodPreference(emptyList(), listOf("CAFE"))))
            .recommend(RecommendPlacesQuery(bbox, 50, 7, "CAFE"))

        assertEquals(setOf(cafe), query.calls.single().second)
        assertEquals(listOf(2L, 4L), ranking.lastIds)
        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals(listOf(2L, 4L), result.items.map { it.id })
    }

    @Test
    fun `싫은 음식은 리뷰 5건 이상이어도 뺀다`() {
        val query = FakeQueryPort(listOf(place(1, cafe), place(2, bakery)))
        val result = service(query, FakeRankingPort(Ranking(RankingStrategy.ALS, listOf(2, 1))), preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), listOf("CAFE")), reviewCount = 9))
            .recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(RankingStrategy.ALS, result.strategy)
        assertEquals(listOf(2L), result.items.map { it.id })
    }

    @Test
    fun `취향이 없는 유저는 지금과 같다`() {
        val query = FakeQueryPort(manySushi)
        val result = service(query, FakeRankingPort(), preferences = FakePreferencePort(null))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals((1L..20L).toList(), result.items.map { it.id })
        assertEquals(listOf<Triple<Int, Set<String>, Set<String>?>>(Triple(5000, emptySet(), null)), query.calls)
    }

    @Test
    fun `비로그인은 취향을 읽지 않는다`() {
        val preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), listOf("CAFE")))
        val result = service(FakeQueryPort(manySushi), FakeRankingPort(), preferences = preferences)
            .recommend(RecommendPlacesQuery(bbox, 20, null))

        assertEquals(0, preferences.tasteCalls)
        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals((1L..20L).toList(), result.items.map { it.id })
    }

    @Test
    fun `취향을 못 읽으면 추천을 실패시키지 않고 취향 없이 응답한다`() {
        val preferences = FakePreferencePort(error = IllegalStateException("db down"))
        val result = service(FakeQueryPort(manySushi), FakeRankingPort(), preferences = preferences)
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals((1L..20L).toList(), result.items.map { it.id })
    }

    // ---- engine=taste (spec/features/place-taste-recommend.md)

    private val noodle = "I20105"

    /** 가운데(127.0, 37.55)에서 동쪽으로 id 순으로 멀어진다. */
    private fun near(id: Long, raw: String, reviews: Int = 0, rating: Double? = null) =
        PlaceSummary(id, "p$id", "KOREAN", 37.55, 127.0 + id * 0.0001, reviews, rating, rawCategory = raw)

    private fun taste(query: FakeQueryPort, ranking: FakeRankingPort = FakeRankingPort(), preferences: FakePreferencePort = FakePreferencePort(), candidateLimit: Int = 5000) =
        service(query, ranking, candidateLimit, preferences, RecommendEngine.TASTE)

    private val koreanAndSushi = (1L..30L).map { near(it, "I20101", reviews = 100) } + (31L..60L).map { near(it, sushi) }

    @Test
    fun `taste - 최애 SUSHI, 리뷰 0건이면 recommend를 부르지 않고 초밥 14곳을 2대1로 섞고 preference`() {
        val ranking = FakeRankingPort(down = true)
        val result = taste(FakeQueryPort(koreanAndSushi), ranking, FakePreferencePort(FoodPreference(listOf("SUSHI"), emptyList())))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(0, ranking.calls)
        assertEquals(RankingStrategy.PREFERENCE, result.strategy)
        assertEquals(14, result.items.count { it.rawCategory == sushi })
        assertEquals(listOf(true, true, false, true, true, false), result.items.take(6).map { it.rawCategory == sushi })
    }

    @Test
    fun `taste - 국수집 5점이면 국수집이 위로, 1점이면 그 가게는 빠지고 다른 국수집은 아래로, 2점이면 빠지지 않고 아래로`() {
        val candidates = (1L..5L).map { near(it, "I20101") } + (11L..13L).map { near(it, noodle) } + (21L..23L).map { near(it, cafe) }
        fun run(rating: Int) = taste(FakeQueryPort(candidates), preferences = FakePreferencePort(reviews = listOf(MyReview(11, noodle, rating))))
            .recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertTrue(run(5).items.take(2).all { it.rawCategory == noodle })
        val hated = run(1)
        assertEquals(RankingStrategy.PREFERENCE, hated.strategy)
        assertFalse(11L in hated.items.map { it.id })
        assertEquals(setOf(12L, 13L), hated.items.takeLast(2).map { it.id }.toSet())
        assertEquals(setOf(11L, 12L, 13L), run(2).items.takeLast(3).map { it.id }.toSet())
    }

    @Test
    fun `taste - 국수집 하나를 즐겨찾기하면 preference이고 국수집이 위로, 없으면 popularity`() {
        val candidates = (1L..5L).map { near(it, cafe, reviews = 10, rating = 5.0) } + (11L..13L).map { near(it, noodle) }
        fun run(bookmarks: List<MyBookmark>) = taste(FakeQueryPort(candidates), preferences = FakePreferencePort(bookmarks = bookmarks))
            .recommend(RecommendPlacesQuery(bbox, 50, 7))

        val saved = run(listOf(MyBookmark(13, noodle)))
        val removed = run(emptyList())

        assertEquals(RankingStrategy.PREFERENCE, saved.strategy)
        assertTrue(saved.items.take(2).all { it.rawCategory == noodle })
        assertEquals(RankingStrategy.POPULARITY, removed.strategy)
        assertEquals((1L..5L).toSet(), removed.items.take(5).map { it.id }.toSet())
    }

    @Test
    fun `taste - 취향 없음과 비로그인은 평판 순(5점, 리뷰 없음, 1점)이고 popularity`() {
        val candidates = listOf(near(1, "I20101"), near(2, "I20101", reviews = 10, rating = 5.0), near(3, "I20101"), near(4, "I20101", reviews = 2, rating = 1.0))
        val preferences = FakePreferencePort(FoodPreference(emptyList(), listOf("CAFE")))

        val none = taste(FakeQueryPort(candidates), preferences = preferences).recommend(RecommendPlacesQuery(bbox, 50, 7))
        val anonymousPreferences = FakePreferencePort()
        val anonymous = taste(FakeQueryPort(candidates), preferences = anonymousPreferences).recommend(RecommendPlacesQuery(bbox, 50, null))

        listOf(none, anonymous).forEach {
            assertEquals(RankingStrategy.POPULARITY, it.strategy)
            assertEquals(2L, it.items.first().id)
            assertEquals(setOf(1L, 3L), it.items.subList(1, 3).map { p -> p.id }.toSet())
            assertEquals(4L, it.items.last().id)
        }
        assertEquals(0, anonymousPreferences.signalCalls)
    }

    @Test
    fun `taste - 후보는 칸마다 고르게 고르고 싫은 음식은 빼고, 점수가 양수인 음식은 따로 불러와 먼저 뽑는다`() {
        val query = FakeQueryPort(koreanAndSushi + listOf(near(70, cafe)))
        val result = taste(query, candidateLimit = 3, preferences = FakePreferencePort(FoodPreference(listOf("SUSHI"), listOf("CAFE"))))
            .recommend(RecommendPlacesQuery(bbox, 6, 7))

        assertEquals(
            listOf<Triple<Int, Set<String>, Set<String>?>>(Triple(3, setOf(cafe), null), Triple(6, setOf(cafe), setOf(sushi))),
            query.calls,
        )
        assertEquals(listOf(true, true), query.spreadFlags)
        assertEquals(listOf(true, true, false, true, true, false), result.items.map { it.rawCategory == sushi })
        assertTrue(result.items.none { it.rawCategory == cafe })
    }

    @Test
    fun `taste - 취향을 못 읽으면 실패하지 않고 취향 없이 popularity`() {
        val result = taste(FakeQueryPort(koreanAndSushi), preferences = FakePreferencePort(error = IllegalStateException("db down")))
            .recommend(RecommendPlacesQuery(bbox, 20, 7))

        assertEquals(RankingStrategy.POPULARITY, result.strategy)
        assertEquals(20, result.items.size)
    }

    @Test
    fun `als - 후보도 가운데에서 가까운 순으로 고른다`() {
        val query = FakeQueryPort(listOf(place(1)))
        service(query, FakeRankingPort()).recommend(RecommendPlacesQuery(bbox, 50, 7))

        assertEquals(listOf(true), query.nearCenterFlags)
        assertEquals(listOf(false), query.spreadFlags)
    }
}
