package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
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
        val candidates = placeQueryPort.findActiveInBbox(query.bbox, null, candidateLimit)
        val userId = query.userId
        if (candidates.isEmpty() || userId == null) {
            return RecommendPlacesResult(RankingStrategy.POPULARITY, candidates.take(query.limit))
        }
        val ranking = rankingPort.rank(userId, candidates.map { it.id })
        return RecommendPlacesResult(ranking.strategy, applyRanking(candidates, ranking.rankedIds).take(query.limit))
    }
}
