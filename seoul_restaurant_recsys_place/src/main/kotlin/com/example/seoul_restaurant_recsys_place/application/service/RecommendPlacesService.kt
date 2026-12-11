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
import com.example.seoul_restaurant_recsys_place.domain.Taste
import com.example.seoul_restaurant_recsys_place.domain.applyRanking
import com.example.seoul_restaurant_recsys_place.domain.applyTaste
import com.example.seoul_restaurant_recsys_place.domain.mergeByPopularity

class RecommendPlacesService(
    private val placeQueryPort: PlaceQueryPort,
    private val rankingPort: RankingPort,
    private val candidateLimit: Int,
    private val foodPreferencePort: FoodPreferencePort,
) : RecommendPlacesUseCase {

    override fun recommend(query: RecommendPlacesQuery): RecommendPlacesResult {
        query.category?.let {
            if (!placeQueryPort.categoryExists(it)) throw UnknownCategoryException(it)
        }
        val userId = query.userId
        val taste = userId?.let { loadTaste(it) } ?: Taste.NONE
        val candidates = findCandidates(query, taste)
        if (candidates.isEmpty() || userId == null) {
            return RecommendPlacesResult(RankingStrategy.POPULARITY, candidates.take(query.limit))
        }
        val ranking = rankingPort.rank(userId, candidates.map { it.id })
        val (strategy, ordered) = applyTaste(ranking.strategy, applyRanking(candidates, ranking.rankedIds), taste)
        return RecommendPlacesResult(strategy, ordered.take(query.limit))
    }

    /**
     * 업종·싫은 음식은 후보를 고를 때 거른다: 추천 뒤에 거르면 후보 상한 밖의 업종이 빠진다.
     * 최애는 후보 상한 밖에 있어도 화면에 나오도록 limit 개를 따로 불러와 합친다.
     */
    private fun findCandidates(query: RecommendPlacesQuery, taste: Taste): List<PlaceSummary> {
        val disliked = taste.dislikedRawCategories
        val candidates = placeQueryPort.findActiveInBbox(query.bbox, query.category, candidateLimit, disliked)
        if (taste.favoriteRawCategories.isEmpty()) return candidates
        val favorites = placeQueryPort.findActiveInBbox(query.bbox, query.category, query.limit, disliked, taste.favoriteRawCategories)
        return mergeByPopularity(candidates, favorites)
    }

    /** 취향을 못 읽으면(DB 오류) 추천을 실패시키지 않고 취향 없이 간다. 어댑터가 WARN 로그를 남긴다 (여기는 방어선) */
    private fun loadTaste(userId: Long): Taste = try {
        val stored = foodPreferencePort.findWithReviewCount(userId, Taste.FAVORITE_REVIEW_LIMIT)
        Taste.of(stored.preference, stored.reviewCount)
    } catch (_: Exception) {
        Taste.NONE
    }
}
