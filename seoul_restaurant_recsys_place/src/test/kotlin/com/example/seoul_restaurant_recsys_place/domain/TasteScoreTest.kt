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
    fun `리뷰 5점 +3, 4점 +2, 3점 0, 2점 -2, 1점 -3`() {
        fun one(rating: Int) = TasteProfile.of(null, listOf(MyReview(1, noodle, rating))).scoreOf(noodle)

        assertEquals(0.5, one(5))
        assertEquals(2.0 / 6, one(4))
        assertEquals(0.0, one(3))
        assertEquals(-2.0 / 6, one(2))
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
        val taste = TasteProfile.of(null, listOf(MyReview(1, noodle, 1)))

        assertEquals(-0.5, taste.scoreOf(noodle))
        assertEquals(0.0, taste.scoreOf(koreanSetMeal))
    }

    @Test
    fun `자기 점수와 같은 업종에서 받은 절반을 더한다`() {
        // 최애 SUSHI(+3) → 라멘에 +1.5, 라멘 1점 리뷰 -3 → -1.5 / 6
        val taste = TasteProfile.of(likes("SUSHI"), listOf(MyReview(9, ramen, 1)))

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
    fun `1점을 준 가게만 제외 목록에 들어간다 (목록에 없는 소분류도), 2점은 빼지 않는다`() {
        val taste = TasteProfile.of(null, listOf(MyReview(1, noodle, 1), MyReview(2, "Z99999", 1), MyReview(3, noodle, 2), MyReview(4, noodle, 3)))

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
        assertTrue(ordered.take(2).all { it.rawCategory == noodle })
    }

    // ---- 가까움, 평판

    private val bbox = BoundingBox(126.98, 37.49, 127.02, 37.51) // 가운데 (127.0, 37.5)

    private fun at(lng: Double, lat: Double, reviews: Int = 0, rating: Double? = null, id: Long = 1, raw: String? = null) =
        PlaceSummary(id, "p$id", "KOREAN", lat, lng, reviews, rating, rawCategory = raw)

    @Test
    fun `평판은 (평균 별점 - 3) 나누기 2 곱하기 리뷰 수 나누기 리뷰 수+5, 리뷰가 없으면 0`() {
        assertEquals(0.0, reputation(at(127.0, 37.5)))
        assertEquals(0.25, reputation(at(127.0, 37.5, reviews = 5, rating = 4.0)), 1e-9)
        assertEquals(1.0 / 6, reputation(at(127.0, 37.5, reviews = 1, rating = 5.0)), 1e-9)
        assertEquals(-1.0 / 6, reputation(at(127.0, 37.5, reviews = 1, rating = 1.0)), 1e-9)
        assertEquals(0.0, reputation(at(127.0, 37.5, reviews = 3, rating = null)))
    }

    // ---- 정렬 (spec/features/front-map-dots.md: 점수가 높은 가게 먼저, 동점만 퍼뜨린다)

    /** 가운데에서 동쪽으로 id 순으로 늘어선다 (모두 같은 칸). */
    private fun line(ids: LongRange, raw: String, reviews: Int = 0, rating: Double? = null) =
        ids.map { at(127.0 + (it % 100) * 0.0001, 37.5, reviews, rating, it, raw) }

    private val korean = koreanSetMeal

    @Test
    fun `비로그인은 5점 가게, 리뷰 없는 가게, 1점 가게 순이고 popularity`() {
        val one = at(127.0, 37.5, 1, 1.0, id = 1)
        val none = at(127.001, 37.5, id = 2)
        val five = at(127.019, 37.509, 1, 5.0, id = 3) // 모서리

        val (strategy, ordered) = rankByTaste(listOf(one, none, five), bbox, TasteProfile.NONE)

        assertEquals(RankingStrategy.POPULARITY, strategy)
        assertEquals(listOf(3L, 2L, 1L), ordered.map { it.id })
    }

    @Test
    fun `점수가 다르면 화면 가장자리에 있어도 점수가 높은 가게가 먼저다 (같은 묶음)`() {
        val centerSushi = at(127.0, 37.5, id = 1, raw = sushi)
        val edgeSushi = at(127.0199, 37.5099, 2, 4.0, id = 2, raw = sushi)
        val centerKorean = at(127.0, 37.5, id = 3, raw = korean)
        val edgeKorean = at(126.9801, 37.4901, 1, 5.0, id = 4, raw = korean)

        val (_, ordered) = rankByTaste(listOf(centerSushi, centerKorean, edgeSushi, edgeKorean), bbox, TasteProfile.of(likes("SUSHI"), emptyList()))

        assertEquals(listOf(2L, 1L, 4L, 3L), ordered.map { it.id })
    }

    @Test
    fun `점수 = 0_6 취향 + 0_15 평판, 가까움은 보지 않는다`() {
        val ramen5 = at(126.981, 37.491, 5, 5.0, id = 1, raw = ramen) // 0.6 × 0.25 + 0.15 × 0.5 = 0.225
        val sushiNone = at(127.0, 37.5, id = 2, raw = sushi) // 0.3
        val ramenNone = at(127.0, 37.5, id = 3, raw = ramen) // 0.15

        val (_, ordered) = rankByTaste(listOf(ramenNone, ramen5, sushiNone), bbox, TasteProfile.of(likes("SUSHI"), emptyList()))

        assertEquals(listOf(2L, 1L, 3L), ordered.map { it.id })
    }

    /** 4 × 5 칸에서 (col, row) 칸의 가운데. col 은 서→동, row 는 남→북. */
    private fun cellCenter(col: Int, row: Int) =
        Pair(bbox.minLng + (col + 0.5) * (bbox.maxLng - bbox.minLng) / 4, bbox.minLat + (row + 0.5) * (bbox.maxLat - bbox.minLat) / 5)

    @Test
    fun `동점이면 4x5 칸을 돌아가며 한 곳씩 뽑고 칸 안은 scatterKey 순이다`() {
        var id = 0L
        val places = (0 until 5).flatMap { row ->
            (0 until 4).flatMap { col ->
                val (lng, lat) = cellCenter(col, row)
                listOf(at(lng + 0.001, lat, id = ++id), at(lng, lat, id = ++id))
            }
        }
        // 칸마다 두 가게 가운데 scatterKey 가 작은 쪽이 앞 20곳에 든다
        val expectedFirst = places.chunked(2).map { pair -> pair.minBy { SpreadGrid.scatterKey(it.id) }.id }

        val (_, ordered) = rankByTaste(places.shuffled(java.util.Random(3)), bbox, TasteProfile.NONE)

        assertEquals(expectedFirst, ordered.take(20).map { it.id })
        assertEquals(places.map { it.id }.toSet() - expectedFirst.toSet(), ordered.drop(20).map { it.id }.toSet())
    }

    /** front-map-dots.md 2026-12-26 변경: 칸 가운데에 몰려 바둑판처럼 보이면 안 된다 */
    @Test
    fun `동점 가게가 칸마다 많으면 뽑힌 20곳은 칸 가운데에 몰리지 않는다`() {
        val random = java.util.Random(11)
        val places = (1L..2782L).map {
            at(bbox.minLng + random.nextDouble() * 0.04, bbox.minLat + random.nextDouble() * 0.02, id = it)
        }
        val cellW = 0.04 / 4
        val cellH = 0.02 / 5

        val top = rankByTaste(places, bbox, TasteProfile.NONE).second.take(20)

        // 칸 가운데에서 떨어진 거리(칸 크기 기준, 0~0.5)의 평균. 고르게 흩어지면 약 0.25, 가운데에 몰리면 0에 가깝다
        val offset = top.map {
            val dx = ((it.lng - bbox.minLng) / cellW).let { v -> v - kotlin.math.floor(v) - 0.5 }
            val dy = ((it.lat - bbox.minLat) / cellH).let { v -> v - kotlin.math.floor(v) - 0.5 }
            maxOf(kotlin.math.abs(dx), kotlin.math.abs(dy))
        }.average()
        assertTrue(offset > 0.15, "offset=$offset")
    }

    @Test
    fun `같은 가게들이면 들어온 순서가 달라도 같은 결과다`() {
        val random = java.util.Random(5)
        val places = (1L..300L).map {
            at(bbox.minLng + random.nextDouble() * 0.04, bbox.minLat + random.nextDouble() * 0.02, id = it)
        }

        val first = rankByTaste(places, bbox, TasteProfile.NONE).second.map { it.id }
        val second = rankByTaste(places.shuffled(java.util.Random(9)), bbox, TasteProfile.NONE).second.map { it.id }

        assertEquals(first, second)
    }

    @Test
    fun `동점 가게가 화면에 흩어져 있으면 앞 20곳이 화면 폭과 높이의 60% 이상에 걸친다`() {
        val random = java.util.Random(7)
        val places = (1L..2782L).map {
            at(bbox.minLng + random.nextDouble() * 0.04, bbox.minLat + random.nextDouble() * 0.02, id = it)
        }

        val top = rankByTaste(places, bbox, TasteProfile.NONE).second.take(20)

        assertTrue((top.maxOf { it.lng } - top.minOf { it.lng }) / 0.04 >= 0.6)
        assertTrue((top.maxOf { it.lat } - top.minOf { it.lat }) / 0.02 >= 0.6)
    }

    @Test
    fun `동점이면 메뉴 있는 가게가 먼저고 그 안에서 칸마다 퍼진다`() {
        val (westLng, southLat) = cellCenter(0, 0)
        val (eastLng, northLat) = cellCenter(3, 4)
        val places = listOf(
            at(westLng, southLat, id = 1),
            at(westLng, southLat, id = 2).copy(hasMenu = true),
            at(westLng, southLat, id = 3).copy(hasMenu = true),
            at(eastLng, northLat, id = 4).copy(hasMenu = true),
            at(eastLng, northLat, id = 5),
        )

        val (_, ordered) = rankByTaste(places, bbox, TasteProfile.NONE)

        // 메뉴 있는 서남쪽 두 곳(2, 3)은 칸 안 순서(scatterKey)대로, 그 사이에 동북쪽 메뉴 가게 4
        val (firstWest, secondWest) = listOf(2L, 3L).sortedBy { SpreadGrid.scatterKey(it) }
        assertEquals(listOf(firstWest, 4L, secondWest, 1L, 5L), ordered.map { it.id })
    }

    @Test
    fun `메뉴가 있어도 점수가 높은 가게를 앞서지 않는다`() {
        val menu = at(127.0, 37.5, id = 1, raw = korean).copy(hasMenu = true)
        val reviewed = at(127.0, 37.5, 1, 5.0, id = 2, raw = korean)
        val liked = at(127.0, 37.5, id = 3, raw = sushi)

        assertEquals(listOf(2L, 1L), rankByTaste(listOf(menu, reviewed), bbox, TasteProfile.NONE).second.map { it.id })
        assertEquals(listOf(3L, 1L), rankByTaste(listOf(menu, liked), bbox, TasteProfile.of(likes("SUSHI"), emptyList())).second.map { it.id })
    }

    @Test
    fun `가게가 한 칸에만 있으면 그 칸에서 계속 뽑고, 적으면 전부 나온다`() {
        val oneCell = line(1L..30L, korean)

        assertEquals(30, rankByTaste(oneCell, bbox, TasteProfile.NONE).second.size)
        assertEquals(3, rankByTaste(oneCell.take(3), bbox, TasteProfile.NONE).second.size)
    }

    @Test
    fun `bbox 경계와 밖의 가게도 가장 가까운 칸에 들어가 빠지지 않는다`() {
        val places = listOf(at(127.02, 37.51, id = 1), at(126.98, 37.49, id = 2), at(127.05, 37.55, id = 3))

        assertEquals(setOf(1L, 2L, 3L), rankByTaste(places, bbox, TasteProfile.NONE).second.map { it.id }.toSet())
    }

    @Test
    fun `최애 SUSHI, 리뷰 0건이면 20개 중 초밥 14개를 2대1로 섞고 preference`() {
        val candidates = line(1L..30L, korean) + line(31L..60L, sushi)

        val (strategy, ordered) = rankByTaste(candidates.shuffled(java.util.Random(1)), bbox, TasteProfile.of(likes("SUSHI"), emptyList()))
        val top = ordered.take(20)

        assertEquals(RankingStrategy.PREFERENCE, strategy)
        assertEquals(14, top.count { it.rawCategory == sushi })
        assertEquals(listOf(true, true, false, true, true, false), top.take(6).map { it.rawCategory == sushi })
    }

    @Test
    fun `국수집에 5점이면 국수집이 위로 오고, 1점이면 그 가게는 빠지고 다른 국수집은 아래로 간다`() {
        val candidates = line(1L..5L, korean) + line(11L..13L, noodle) + line(21L..23L, cafe)

        val (_, loved) = rankByTaste(candidates, bbox, TasteProfile.of(null, listOf(MyReview(11, noodle, 5))))
        val (strategy, hated) = rankByTaste(candidates, bbox, TasteProfile.of(null, listOf(MyReview(11, noodle, 1))))

        assertTrue(loved.take(2).all { it.rawCategory == noodle })
        assertEquals(RankingStrategy.PREFERENCE, strategy)
        assertFalse(11L in hated.map { it.id })
        assertEquals(setOf(12L, 13L), hated.takeLast(2).map { it.id }.toSet())
    }

    @Test
    fun `국수집에 2점이면 그 가게는 빠지지 않고 국수집이 모두 아래로 간다`() {
        val candidates = line(1L..5L, korean) + line(11L..13L, noodle) + line(21L..23L, cafe)

        val (_, ordered) = rankByTaste(candidates, bbox, TasteProfile.of(null, listOf(MyReview(11, noodle, 2))))

        assertEquals(11, ordered.size)
        assertEquals(setOf(11L, 12L, 13L), ordered.takeLast(3).map { it.id }.toSet())
    }
}
