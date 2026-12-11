package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy

class InvalidUserIdException(message: String) : RuntimeException(message)

data class RecommendPlacesQuery(
    val bbox: BoundingBox,
    val limit: Int = SearchPlacesQuery.DEFAULT_LIMIT,
    /** 없으면 비로그인으로 보고 인기순. */
    val userId: Long? = null,
    /** 업종 코드 1개. 없으면 모든 업종. */
    val category: String? = null,
) {
    init {
        if (limit !in 1..SearchPlacesQuery.MAX_LIMIT) {
            throw InvalidLimitException("limit은 1~${SearchPlacesQuery.MAX_LIMIT} 사이여야 합니다.")
        }
    }
}

data class RecommendPlacesResult(val strategy: RankingStrategy, val items: List<PlaceSummary>)

interface RecommendPlacesUseCase {
    fun recommend(query: RecommendPlacesQuery): RecommendPlacesResult
}
