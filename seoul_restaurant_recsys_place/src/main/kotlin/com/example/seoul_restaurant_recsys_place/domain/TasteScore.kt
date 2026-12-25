package com.example.seoul_restaurant_recsys_place.domain

import kotlin.math.cos
import kotlin.math.floor

/** 내가 쓴 리뷰 한 건 (취향 계산용). [rawCategory]는 그 가게의 소분류코드. */
data class MyReview(val restaurantId: Long, val rawCategory: String?, val rating: Int)

/** 내 즐겨찾기 한 곳 (취향 계산용). [rawCategory]는 그 가게의 소분류코드. */
data class MyBookmark(val restaurantId: Long, val rawCategory: String?)

/**
 * 음식 종류(32개)별 취향 점수 -1~1 (spec/features/place-taste-recommend.md "추천 방식").
 * 최애 +3, 리뷰 5점 +3 / 4점 +2 / 3점 0 / 2점 -2 / 1점 -3 (front-map-dots.md "별점 기본 3점"), 즐겨찾기 +2 를 더해 -6~6으로 자르고 6으로 나눈다.
 * 즐겨찾기한 가게에 내 리뷰가 있으면 리뷰 점수만 쓴다 (spec/features/place-bookmarks.md "추천에 반영").
 * 같은 업종(음식 목록의 종류)의 다른 음식에는 자른 양수의 절반을 더한다.
 */
class TasteProfile private constructor(
    private val byRawCategory: Map<String, Double>,
    /** 점수가 양수인 음식 자체의 소분류 (업종 절반으로 양수가 된 것은 빼고). 후보 상한 밖에서 따로 불러온다 */
    val favoredRawCategories: Set<String>,
    /** 1점을 준 가게. 추천에서 뺀다 (2점은 빼지 않는다) */
    val lowRatedIds: Set<Long>,
    /** 싫어하는 음식의 소분류. 후보에서 뺀다 */
    val dislikedRawCategories: Set<String>,
) {
    /** 점수가 0이 아닌 음식이 하나도 없다 (싫어하는 음식만 있어도 취향 없음). */
    val isEmpty: Boolean = byRawCategory.values.none { it != 0.0 }

    fun scoreOf(rawCategory: String?): Double = rawCategory?.let { byRawCategory[it] } ?: 0.0

    companion object {
        private const val FAVORITE_POINTS = 3
        private const val BOOKMARK_POINTS = 2
        private const val CAP = 6.0
        private const val SAME_GROUP_SHARE = 0.5

        val NONE = of(null, emptyList())

        fun of(preference: FoodPreference?, reviews: List<MyReview>, bookmarks: List<MyBookmark> = emptyList()): TasteProfile {
            val typeByRaw = FoodCatalog.groups.flatMap { g -> g.types.flatMap { t -> t.rawCategories.map { it to t } } }.toMap()
            val points = HashMap<String, Int>()
            preference?.likes?.forEach { points.merge(it, FAVORITE_POINTS, Int::plus) }
            reviews.forEach { r -> r.rawCategory?.let(typeByRaw::get)?.let { points.merge(it.code, reviewPoints(r.rating), Int::plus) } }
            val reviewedIds = reviews.mapTo(HashSet()) { it.restaurantId }
            bookmarks.filter { it.restaurantId !in reviewedIds }
                .forEach { b -> b.rawCategory?.let(typeByRaw::get)?.let { points.merge(it.code, BOOKMARK_POINTS, Int::plus) } }
            val own = points.mapValues { (_, p) -> p.toDouble().coerceIn(-CAP, CAP) }

            val byRaw = HashMap<String, Double>()
            FoodCatalog.groups.forEach { group ->
                group.types.forEach { type ->
                    val shared = group.types.filter { it != type }.sumOf { maxOf(own[it.code] ?: 0.0, 0.0) } * SAME_GROUP_SHARE
                    val score = ((own[type.code] ?: 0.0) + shared).coerceIn(-CAP, CAP) / CAP
                    type.rawCategories.forEach { byRaw[it] = score }
                }
            }
            return TasteProfile(
                byRawCategory = byRaw,
                favoredRawCategories = FoodCatalog.rawCategoriesOf(own.filterValues { it > 0 }.keys),
                lowRatedIds = reviews.filter { it.rating <= 1 }.map { it.restaurantId }.toSet(),
                dislikedRawCategories = FoodCatalog.rawCategoriesOf(preference?.dislikes.orEmpty()),
            )
        }

        private fun reviewPoints(rating: Int): Int = when (rating) {
            5 -> 3
            4 -> 2
            3 -> 0
            2 -> -2
            else -> -3
        }
    }
}

private const val TASTE_WEIGHT = 0.6
private const val REPUTATION_WEIGHT = 0.15
private const val REPUTATION_PRIOR = 5
private const val NEUTRAL_RATING = 3.0

/** 동점을 퍼뜨릴 칸: bbox 를 가로 [COLS] × 세로 [ROWS] 로 나눈다 (spec/features/front-map-dots.md). 후보 조회 SQL 도 같은 칸을 쓴다. */
object SpreadGrid {
    const val COLS = 4
    const val ROWS = 5

    /** 칸 번호 row * COLS + col (row 는 남→북, col 은 서→동). bbox 밖은 가장 가까운 칸이다. */
    fun cellOf(place: PlaceSummary, bbox: BoundingBox): Int = rowOf(place, bbox) * COLS + colOf(place, bbox)

    fun cellWidth(bbox: BoundingBox) = (bbox.maxLng - bbox.minLng) / COLS
    fun cellHeight(bbox: BoundingBox) = (bbox.maxLat - bbox.minLat) / ROWS

    private fun colOf(place: PlaceSummary, bbox: BoundingBox) = floor((place.lng - bbox.minLng) / cellWidth(bbox)).toInt().coerceIn(0, COLS - 1)
    private fun rowOf(place: PlaceSummary, bbox: BoundingBox) = floor((place.lat - bbox.minLat) / cellHeight(bbox)).toInt().coerceIn(0, ROWS - 1)

    /**
     * 칸을 번호 순으로 돌아가며 한 곳씩 놓는다. 칸 안은 칸 가운데에서 가까운 순, 같으면 id 순이다.
     * 경도 1도는 위도 1도보다 짧으므로 경도 차에 가운데 위도의 cos 를 곱한다.
     */
    fun spread(places: List<PlaceSummary>, bbox: BoundingBox): List<PlaceSummary> {
        if (places.size <= 1) return places
        val k = cos(Math.toRadians((bbox.minLat + bbox.maxLat) / 2))
        val queues = places.groupBy { cellOf(it, bbox) }.toSortedMap().values.map { inCell ->
            val first = inCell.first()
            val centerLng = bbox.minLng + (colOf(first, bbox) + 0.5) * cellWidth(bbox)
            val centerLat = bbox.minLat + (rowOf(first, bbox) + 0.5) * cellHeight(bbox)
            fun distance(p: PlaceSummary): Double {
                val dx = (p.lng - centerLng) * k
                val dy = p.lat - centerLat
                return dx * dx + dy * dy
            }
            inCell.sortedWith(compareBy<PlaceSummary>({ distance(it) }, { it.id })).iterator()
        }
        val result = ArrayList<PlaceSummary>(places.size)
        while (result.size < places.size) {
            queues.forEach { if (it.hasNext()) result.add(it.next()) }
        }
        return result
    }
}

/** 평판 -1~1: 리뷰가 있으면 (평균 별점 - 3) / 2 × 리뷰 수 / (리뷰 수 + 5), 없으면 0. 1점 리뷰만 있는 가게는 리뷰 없는 가게보다 아래다. */
fun reputation(place: PlaceSummary): Double {
    val avg = place.ratingAvg ?: return 0.0
    if (place.reviewCount <= 0) return 0.0
    return (avg - NEUTRAL_RATING) / 2 * place.reviewCount / (place.reviewCount + REPUTATION_PRIOR)
}

/**
 * 취향 추천 순서 (spec/features/front-map-dots.md). 점수가 높은 가게가 화면 어디에 있든 먼저고, 동점끼리만 화면에 퍼뜨린다.
 * 동점이면 메뉴 있는 가게를 먼저 퍼뜨리고 나머지를 잇는다 (spec/features/place-menus.md).
 * - 취향 없음: 평판 순, POPULARITY
 * - 취향 있음: 1점 가게를 빼고 `0.6 취향 + 0.15 평판` 순으로 놓은 뒤,
 *   취향이 양수인 가게와 나머지를 2:1로 번갈아 놓는다. PREFERENCE
 */
fun rankByTaste(candidates: List<PlaceSummary>, bbox: BoundingBox, taste: TasteProfile): Pair<RankingStrategy, List<PlaceSummary>> {
    if (taste.isEmpty) return RankingStrategy.POPULARITY to orderByScore(candidates, bbox, ::reputation)
    val kept = candidates.filter { it.id !in taste.lowRatedIds }
    val ordered = orderByScore(kept, bbox) { TASTE_WEIGHT * taste.scoreOf(it.rawCategory) + REPUTATION_WEIGHT * reputation(it) }
    return RankingStrategy.PREFERENCE to interleave(ordered) { taste.scoreOf(it.rawCategory) > 0 }
}

// + 0.0 은 -0.0 을 0.0 으로 바꾼다: 박싱한 Double 은 둘을 다른 키로 본다
private fun orderByScore(places: List<PlaceSummary>, bbox: BoundingBox, score: (PlaceSummary) -> Double): List<PlaceSummary> =
    places.groupBy { score(it) + 0.0 }.toSortedMap(reverseOrder()).values.flatMap { tied ->
        val (withMenu, withoutMenu) = tied.partition { it.hasMenu }
        SpreadGrid.spread(withMenu, bbox) + SpreadGrid.spread(withoutMenu, bbox)
    }
