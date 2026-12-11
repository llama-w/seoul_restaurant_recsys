package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.RecommendEngine
import com.example.seoul_restaurant_recsys_place.domain.Taste
import com.example.seoul_restaurant_recsys_place.domain.TasteProfile
import com.example.seoul_restaurant_recsys_place.domain.applyRanking
import com.example.seoul_restaurant_recsys_place.domain.applyTaste
import com.example.seoul_restaurant_recsys_place.domain.mergeByPopularity
import com.example.seoul_restaurant_recsys_place.domain.rankByTaste

/**
 * engine=taste(기본): 취향 + 평판 점수로 place 안에서 정렬하고 동점은 화면에 퍼뜨린다 (front-map-dots.md). recommend 를 부르지 않는다.
 * engine=als: recommend 의 ALS 순위에 최애 2:1 을 섞는다 (place-recommend.md, user-onboarding.md).
 */
class RecommendPlacesService(
    private val placeQueryPort: PlaceQueryPort,
    private val rankingPort: RankingPort,
    private val candidateLimit: Int,
    private val foodPreferencePort: FoodPreferencePort,
    private val engine: RecommendEngine = RecommendEngine.TASTE,
) : RecommendPlacesUseCase {

    override fun recommend(query: RecommendPlacesQuery): RecommendPlacesResult {
        query.category?.let {
            if (!placeQueryPort.categoryExists(it)) throw UnknownCategoryException(it)
        }
        return when (engine) {
            RecommendEngine.TASTE -> recommendByTaste(query)
            RecommendEngine.ALS -> recommendByAls(query)
        }
    }

    private fun recommendByTaste(query: RecommendPlacesQuery): RecommendPlacesResult {
        val taste = query.userId?.let { loadTasteProfile(it) } ?: TasteProfile.NONE
        val candidates = findCandidates(query, taste.dislikedRawCategories, taste.favoredRawCategories, spread = true)
        val (strategy, ordered) = rankByTaste(candidates, query.bbox, taste)
        return RecommendPlacesResult(strategy, ordered.take(query.limit))
    }

    private fun recommendByAls(query: RecommendPlacesQuery): RecommendPlacesResult {
        val userId = query.userId
        val taste = userId?.let { loadTaste(it) } ?: Taste.NONE
        val candidates = findCandidates(query, taste.dislikedRawCategories, taste.favoriteRawCategories)
        if (candidates.isEmpty() || userId == null) {
            return RecommendPlacesResult(RankingStrategy.POPULARITY, candidates.take(query.limit))
        }
        val ranking = rankingPort.rank(userId, candidates.map { it.id })
        val (strategy, ordered) = applyTaste(ranking.strategy, applyRanking(candidates, ranking.rankedIds), taste)
        return RecommendPlacesResult(strategy, ordered.take(query.limit))
    }

    /**
     * 업종·싫은 음식은 후보를 고를 때 거른다: 추천 뒤에 거르면 후보 상한 밖의 업종이 빠진다.
     * engine=taste 는 후보를 칸마다 고르게 가져온다: 가운데에서 가까운 순이면 넓은 화면의 가장자리가 빠진다.
     * 좋아하는 음식은 후보 상한 밖에 있어도 화면에 나오도록 limit 개를 따로 불러와 합친다.
     */
    private fun findCandidates(query: RecommendPlacesQuery, disliked: Set<String>, favored: Set<String>, spread: Boolean = false): List<PlaceSummary> {
        val candidates = placeQueryPort.findActiveInBbox(query.bbox, query.category, candidateLimit, disliked, nearCenterFirst = true, spreadOverGrid = spread)
        if (favored.isEmpty()) return candidates
        val favorites = placeQueryPort.findActiveInBbox(query.bbox, query.category, query.limit, disliked, favored, nearCenterFirst = true, spreadOverGrid = spread)
        return mergeByPopularity(candidates, favorites)
    }

    /** 취향을 못 읽으면(DB 오류) 추천을 실패시키지 않고 취향 없이 간다. 어댑터가 WARN 로그를 남긴다 (여기는 방어선) */
    private fun loadTasteProfile(userId: Long): TasteProfile = try {
        val signals = foodPreferencePort.findTasteSignals(userId)
        TasteProfile.of(signals.preference, signals.reviews, signals.bookmarks)
    } catch (_: Exception) {
        TasteProfile.NONE
    }

    private fun loadTaste(userId: Long): Taste = try {
        val stored = foodPreferencePort.findWithReviewCount(userId, Taste.FAVORITE_REVIEW_LIMIT)
        Taste.of(stored.preference, stored.reviewCount)
    } catch (_: Exception) {
        Taste.NONE
    }
}
