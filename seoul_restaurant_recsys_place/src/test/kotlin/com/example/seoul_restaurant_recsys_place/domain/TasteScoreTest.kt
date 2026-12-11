package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** 취향 + 거리 추천의 점수 규칙 (spec/features/place-taste-recommend.md). */
class TasteScoreTest {

    private val sushi = "I20301"
    private val ramen = "I20303"
    private val noodle = "I20105"
    private val koreanSetMeal = "I20101"
    private val cafe = "I21201"

    private fun likes(vararg codes: String) = FoodPreference(codes.toList(), emptyList())

    // ---- 취향

    @Test
    fun `최애 SUSHI면 초밥 0_5, 같은 일식의 라멘은 절반 0_25, 한식은 0`() {
        val taste = TasteProfile.of(likes("SUSHI"), emptyList())

        assertEquals(0.5, taste.scoreOf(sushi))
        assertEquals(0.25, taste.scoreOf(ramen))
        assertEquals(0.0, taste.scoreOf(koreanSetMeal))
        assertFalse(taste.isEmpty)
    }

    @Test
    fun `리뷰 5점 +3, 4점 +2, 3점 0, 1~2점 -3`() {
        fun one(rating: Int) = TasteProfile.of(null, listOf(MyReview(1, noodle, rating))).scoreOf(noodle)

        assertEquals(0.5, one(5))
        assertEquals(2.0 / 6, one(4))
        assertEquals(0.0, one(3))
        assertEquals(-0.5, one(2))
        assertEquals(-0.5, one(1))
    }

    @Test
    fun `합은 -6~6으로 자른다`() {
        val many = (1L..3L).map { MyReview(it, sushi, 5) }
        val taste = TasteProfile.of(likes("SUSHI"), many) // 3 + 9 = 12 → 6
        val hated = TasteProfile.of(null, (1L..4L).map { MyReview(it, noodle, 1) }) // -12 → -6

        assertEquals(1.0, taste.scoreOf(sushi))
        assertEquals(0.5, taste.scoreOf(ramen)) // 자른 값 6의 절반
        assertEquals(-1.0, hated.scoreOf(noodle))
    }

    @Test
    fun `같은 업종에는 양수만 절반 주고 음수는 퍼뜨리지 않는다`() {
        val taste = TasteProfile.of(null, listOf(MyReview(1, noodle, 2)))

        assertEquals(-0.5, taste.scoreOf(noodle))
        assertEquals(0.0, taste.scoreOf(koreanSetMeal))
    }

    @Test
    fun `자기 점수와 같은 업종에서 받은 절반을 더한다`() {
        // 최애 SUSHI(+3) → 라멘에 +1.5, 라멘 2점 리뷰 -3 → -1.5 / 6
        val taste = TasteProfile.of(likes("SUSHI"), listOf(MyReview(9, ramen, 2)))

        assertEquals(-0.25, taste.scoreOf(ramen))
    }

    @Test
    fun `해산물처럼 소분류가 둘인 음식은 둘 다 같은 점수`() {
        val taste = TasteProfile.of(likes("SEAFOOD"), emptyList())

        assertEquals(0.5, taste.scoreOf("I20112"))
        assertEquals(0.5, taste.scoreOf("I20113"))
    }

    @Test
    fun `목록에 없는 소분류와 null은 0이고 그 리뷰는 취향에 들어가지 않는다`() {
        val taste = TasteProfile.of(null, listOf(MyReview(1, "Z99999", 5), MyReview(2, null, 5)))

        assertEquals(0.0, taste.scoreOf("Z99999"))
        assertEquals(0.0, taste.scoreOf(null))
        assertTrue(taste.isEmpty)
    }

    @Test
    fun `1~2점을 준 가게는 제외 목록에 들어간다 (목록에 없는 소분류도)`() {
        val taste = TasteProfile.of(null, listOf(MyReview(1, noodle, 2), MyReview(2, "Z99999", 1), MyReview(3, noodle, 3)))

        assertEquals(setOf(1L, 2L), taste.lowRatedIds)
    }

    @Test
    fun `최애·리뷰가 없거나 싫은 음식과 3점 리뷰뿐이면 취향 없음`() {
        assertTrue(TasteProfile.of(null, emptyList()).isEmpty)
        assertTrue(TasteProfile.of(FoodPreference(emptyList(), listOf("CAFE")), emptyList()).isEmpty)
        assertTrue(TasteProfile.of(null, listOf(MyReview(1, noodle, 3))).isEmpty)
    }

    @Test
    fun `싫은 음식은 소분류로 바꿔 둔다`() {
        val taste = TasteProfile.of(FoodPreference(emptyList(), listOf("CAFE", "SEAFOOD")), emptyList())

        assertEquals(setOf(cafe, "I20112", "I20113"), taste.dislikedRawCategories)
    }

    @Test
    fun `점수가 양수인 음식 자체의 소분류 (업종 절반은 빼고)`() {
        val taste = TasteProfile.of(likes("SUSHI"), listOf(MyReview(1, noodle, 4), MyReview(2, cafe, 1)))

        assertEquals(setOf(sushi, noodle), taste.favoredRawCategories)
    }

    // ---- 즐겨찾기 (spec/features/place-bookmarks.md "추천에 반영")

    @Test
    fun `즐겨찾기한 국수집 하나면 국수 +2, 같은 한식에는 절반이고 취향이 생긴다`() {
        val taste = TasteProfile.of(null, emptyList(), listOf(MyBookmark(11, noodle)))

        assertEquals(2.0 / 6, taste.scoreOf(noodle))
        assertEquals(1.0 / 6, taste.scoreOf(koreanSetMeal))
        assertFalse(taste.isEmpty)
        assertEquals(setOf(noodle), taste.favoredRawCategories)
    }

    @Test
    fun `즐겨찾기 두 곳이면 +2씩 더한다`() {
        val taste = TasteProfile.of(null, emptyList(), listOf(MyBookmark(11, noodle), MyBookmark(12, noodle)))

        assertEquals(4.0 / 6, taste.scoreOf(noodle))
    }

    @Test
    fun `즐겨찾기한 가게에 내 리뷰가 있으면 리뷰 점수만 쓴다 (5점, 2점)`() {
        listOf(5, 2).forEach { rating ->
            val reviews = listOf(MyReview(11, noodle, rating))
            val withBookmark = TasteProfile.of(null, reviews, listOf(MyBookmark(11, noodle)))
            val reviewOnly = TasteProfile.of(null, reviews)

            assertEquals(reviewOnly.scoreOf(noodle), withBookmark.scoreOf(noodle))
            assertEquals(reviewOnly.lowRatedIds, withBookmark.lowRatedIds)
        }
    }

    @Test
    fun `목록에 없는 소분류나 null 가게의 즐겨찾기는 취향에 들어가지 않는다`() {
        val taste = TasteProfile.of(null, emptyList(), listOf(MyBookmark(1, "Z99999"), MyBookmark(2, null)))

        assertTrue(taste.isEmpty)
    }

    @Test
    fun `즐겨찾기만 있어도 preference이고 국수집이 위로 온다`() {
        val candidates = line(1L..5L, koreanSetMeal) + line(11L..13L, noodle)

        val (strategy, ordered) = rankByTaste(candidates, bbox, TasteProfile.of(null, emptyList(), listOf(MyBookmark(13, noodle))))

        assertEquals(RankingStrategy.PREFERENCE, strategy)
        assertEquals(listOf(11L, 12L), ordered.take(2).map { it.id })
    }

    // ---- 가까움, 평판

    private val bbox = BoundingBox(126.98, 37.49, 127.02, 37.51) // 가운데 (127.0, 37.5)

    private fun at(lng: Double, lat: Double, reviews: Int = 0, rating: Double? = null, id: Long = 1, raw: String? = null) =
        PlaceSummary(id, "p$id", "KOREAN", lat, lng, reviews, rating, rawCategory = raw)

    @Test
    fun `가운데는 1, 모서리는 0, 모서리보다 멀면 0`() {
        assertEquals(1.0, closeness(at(127.0, 37.5), bbox))
        assertEquals(0.0, closeness(at(127.02, 37.51), bbox), 1e-9)
        assertEquals(0.0, closeness(at(127.05, 37.55), bbox))
    }

    @Test
    fun `경도 1도는 위도 1도보다 짧다 (위도 37도에서 cos 배)`() {
        val east = closeness(at(127.005, 37.5), bbox)
        val north = closeness(at(127.0, 37.505), bbox)

        assertTrue(east > north)
    }

    @Test
    fun `평판은 평균 별점 나누기 5 곱하기 리뷰 수 나누기 리뷰 수+5, 리뷰가 없으면 0`() {
        assertEquals(0.0, reputation(at(127.0, 37.5)))
        assertEquals(0.4, reputation(at(127.0, 37.5, reviews = 5, rating = 4.0)), 1e-9)
        assertEquals(0.0, reputation(at(127.0, 37.5, reviews = 3, rating = null)))
    }

    // ---- 정렬

    /** 가운데에서 동쪽으로 step 번째 (가까운 순 = id 순이 되도록). */
    private fun line(ids: LongRange, raw: String, reviews: Int = 0, rating: Double? = null) =
        ids.map { at(127.0 + (it % 100) * 0.0001, 37.5, reviews, rating, it, raw) }

    @Test
    fun `취향이 없으면 평판 순, 같으면 가까운 순이고 popularity`() {
        val far = at(127.01, 37.5, 10, 5.0, id = 1)
        val near = at(127.0, 37.5, 0, null, id = 2)
        val nearer = at(127.001, 37.5, 0, null, id = 3)
        val middle = at(127.005, 37.5, 2, 3.0, id = 4)

        val (strategy, ordered) = rankByTaste(listOf(near, middle, nearer, far), bbox, TasteProfile.NONE)

        assertEquals(RankingStrategy.POPULARITY, strategy)
        assertEquals(listOf(1L, 4L, 2L, 3L), ordered.map { it.id })
    }

    @Test
    fun `최애 SUSHI, 리뷰 0건이면 20개 중 초밥 14개, 각 묶음 안은 가까운 순이고 preference`() {
        val candidates = line(1L..30L, koreanSetMeal) + line(31L..60L, sushi)

        val (strategy, ordered) = rankByTaste(candidates.shuffled(java.util.Random(1)), bbox, TasteProfile.of(likes("SUSHI"), emptyList()))
        val top = ordered.take(20)

        assertEquals(RankingStrategy.PREFERENCE, strategy)
        assertEquals(14, top.count { it.rawCategory == sushi })
        assertEquals(listOf(31L, 32L, 1L, 33L, 34L, 2L), top.take(6).map { it.id })
        assertEquals(top.filter { it.rawCategory == sushi }.map { it.id }, (31L..44L).toList())
        assertEquals(top.filter { it.rawCategory != sushi }.map { it.id }, (1L..6L).toList())
    }

    @Test
    fun `국수집에 5점이면 국수집이 위로 오고, 2점이면 그 가게는 빠지고 다른 국수집은 아래로 간다`() {
        val candidates = line(1L..5L, koreanSetMeal) + line(11L..13L, noodle) + line(21L..23L, cafe)

        val (_, loved) = rankByTaste(candidates, bbox, TasteProfile.of(null, listOf(MyReview(11, noodle, 5))))
        val (strategy, hated) = rankByTaste(candidates, bbox, TasteProfile.of(null, listOf(MyReview(11, noodle, 2))))

        assertEquals(listOf(11L, 12L), loved.take(2).map { it.id })
        assertEquals(RankingStrategy.PREFERENCE, strategy)
        assertFalse(11L in hated.map { it.id })
        assertEquals(listOf(12L, 13L), hated.takeLast(2).map { it.id })
    }

    @Test
    fun `점수 = 0_6 취향 + 0_25 가까움 + 0_15 평판`() {
        // 가까운 일반 가게(0.25)보다 모서리의 초밥집(0.6 × 0.5 = 0.3)이 앞이다. 둘 다 양수 묶음이 아니라 비교되도록 라멘을 쓴다
        val nearKorean = at(127.0, 37.5, id = 1, raw = koreanSetMeal) // 0.25
        val farRamen = at(127.02, 37.51, id = 2, raw = ramen) // 0.6 × 0.25 = 0.15
        val nearRamen = at(127.0, 37.5, id = 3, raw = ramen) // 0.15 + 0.25 = 0.4
        val farSushi = at(127.02, 37.51, id = 4, raw = sushi) // 0.3

        val (_, ordered) = rankByTaste(listOf(nearKorean, farRamen, nearRamen, farSushi), bbox, TasteProfile.of(likes("SUSHI"), emptyList()))

        // 양수 묶음: nearRamen(0.4) > farSushi(0.3) > farRamen(0.15), 나머지: nearKorean
        assertEquals(listOf(3L, 4L, 1L, 2L), ordered.map { it.id })
    }
}
