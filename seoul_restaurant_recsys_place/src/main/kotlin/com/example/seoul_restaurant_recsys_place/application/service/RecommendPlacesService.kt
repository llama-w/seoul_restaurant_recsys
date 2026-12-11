package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.applyRanking

class RecommendPlacesService(
    private val placeQueryPort: PlaceQueryPort,
    private val rankingPort: RankingPort,
    private val candidateLimit: Int,
) : RecommendPlacesUseCase {

    override fun recommend(query: RecommendPlacesQuery): RecommendPlacesResult {
        query.category?.let {
            if (!placeQueryPort.categoryExists(it)) throw UnknownCategoryException(it)
        }
        // 업종은 후보를 고를 때 거른다: 추천 뒤에 거르면 후보 상한 밖의 업종이 빠진다
        val candidates = placeQueryPort.findActiveInBbox(query.bbox, query.category, candidateLimit)
        val userId = query.userId
        if (candidates.isEmpty() || userId == null) {
            return RecommendPlacesResult(RankingStrategy.POPULARITY, candidates.take(query.limit))
        }
        val ranking = rankingPort.rank(userId, candidates.map { it.id })
        return RecommendPlacesResult(ranking.strategy, applyRanking(candidates, ranking.rankedIds).take(query.limit))
    }
}
