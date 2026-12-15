package com.example.seoul_restaurant_recsys_place.domain

/**
 * 추천에 쓰는 취향 (spec/features/user-onboarding.md "추천에 반영").
 * 싫은 음식은 늘 후보에서 빼고, 최애는 리뷰가 [FAVORITE_REVIEW_LIMIT]건 미만일 때만 쓴다.
 */
data class Taste(
    val favoriteRawCategories: Set<String> = emptySet(),
    val dislikedRawCategories: Set<String> = emptySet(),
) {
    companion object {
        const val FAVORITE_REVIEW_LIMIT = 5
        val NONE = Taste()

        fun of(preference: FoodPreference?, reviewCount: Int): Taste {
            if (preference == null) return NONE
            val favorites = if (reviewCount < FAVORITE_REVIEW_LIMIT) FoodCatalog.rawCategoriesOf(preference.likes) else emptySet()
            return Taste(favorites, FoodCatalog.rawCategoriesOf(preference.dislikes))
        }
    }
}

/**
 * 정렬된 후보를 최애와 나머지로 나눠 최애 2 : 나머지 1로 번갈아 놓는다.
 * 각 묶음 안의 순서는 유지하고, 한쪽이 떨어지면 남은 쪽을 그대로 붙인다.
 */
fun interleaveFavorites(ordered: List<PlaceSummary>, favoriteRawCategories: Set<String>): List<PlaceSummary> {
    if (favoriteRawCategories.isEmpty()) return ordered
    return interleave(ordered) { it.rawCategory in favoriteRawCategories }
}

/** [isFavored]인 가게와 나머지를 2:1로 번갈아 놓는다. 각 묶음 안의 순서는 유지하고, 한쪽이 떨어지면 남은 쪽을 붙인다. */
fun interleave(ordered: List<PlaceSummary>, isFavored: (PlaceSummary) -> Boolean): List<PlaceSummary> {
    val (favorites, others) = ordered.partition(isFavored)
    val result = ArrayList<PlaceSummary>(ordered.size)
    val f = favorites.iterator()
    val o = others.iterator()
    while (f.hasNext() || o.hasNext()) {
        repeat(2) { if (f.hasNext()) result.add(f.next()) }
        if (o.hasNext()) result.add(o.next())
    }
    return result
}

/** 최애를 반영한다. 화면에 최애가 있고 바탕이 인기순이면 strategy 를 PREFERENCE 로 바꾼다 (als 는 그대로). */
fun applyTaste(strategy: RankingStrategy, ordered: List<PlaceSummary>, taste: Taste): Pair<RankingStrategy, List<PlaceSummary>> {
    if (ordered.none { it.rawCategory in taste.favoriteRawCategories }) return strategy to ordered
    val reordered = interleaveFavorites(ordered, taste.favoriteRawCategories)
    return (if (strategy == RankingStrategy.POPULARITY) RankingStrategy.PREFERENCE else strategy) to reordered
}
