package com.example.seoul_restaurant_recsys_place.domain

enum class RankingStrategy { ALS, POPULARITY }

/** 정렬 결과. rankedIds 는 recommend 가 정한 후보 ID 순서다. */
data class Ranking(val strategy: RankingStrategy, val rankedIds: List<Long>)

/**
 * rankedIds 순서대로 후보를 놓는다. 후보에 없는 ID와 중복 ID는 무시하고,
 * rankedIds 에 빠진 후보는 원래(인기) 순서대로 뒤에 붙인다. 결과는 항상 후보의 순열이다.
 */
fun applyRanking(candidates: List<PlaceSummary>, rankedIds: List<Long>): List<PlaceSummary> {
    val byId = candidates.associateBy { it.id }
    val placed = LinkedHashSet<Long>()
    val ordered = rankedIds.filter { it in byId && placed.add(it) }.map { byId.getValue(it) }
    return ordered + candidates.filter { it.id !in placed }
}
