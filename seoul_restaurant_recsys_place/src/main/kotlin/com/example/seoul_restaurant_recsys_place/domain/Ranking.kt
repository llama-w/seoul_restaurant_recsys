package com.example.seoul_restaurant_recsys_place.domain

/**
 * PREFERENCE: 취향을 반영했다. engine=taste 면 취향 + 거리 점수(place-taste-recommend.md),
 * engine=als 면 인기순 바탕에 최애를 2:1로 섞었다(user-onboarding.md).
 */
enum class RankingStrategy { ALS, POPULARITY, PREFERENCE }

/** 추천 방식 (`place.recommend.engine`). TASTE 는 place 안에서 끝나고 recommend 를 부르지 않는다. */
enum class RecommendEngine { TASTE, ALS }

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

/** 두 후보 목록을 합쳐 중복을 빼고 인기순(reviewCount 내림차순, 동률이면 id 오름차순)으로 놓는다. 후보 조회 SQL과 같은 순서다. */
fun mergeByPopularity(first: List<PlaceSummary>, second: List<PlaceSummary>): List<PlaceSummary> =
    (first + second).distinctBy { it.id }.sortedWith(compareByDescending<PlaceSummary> { it.reviewCount }.thenBy { it.id })
