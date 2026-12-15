package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

interface PlaceQueryPort {
    fun categoryExists(code: String): Boolean

    /**
     * bbox 안의 영업 중 음식점을 reviewCount 내림차순, 동률이면 id 오름차순으로 최대 limit개 반환한다.
     * [excludedRawCategories]의 소분류는 빼고, [onlyRawCategories]가 있으면 그 소분류만 고른다.
     * [nearCenterFirst]면 reviewCount 동률을 id 대신 bbox 가운데에서 가까운 순으로 고른다 (engine=als 후보).
     * [spreadOverGrid]면 reviewCount 동률을 [com.example.seoul_restaurant_recsys_place.domain.SpreadGrid] 칸을 돌아가며 고른다
     * (칸 안은 칸 가운데에서 가까운 순, engine=taste 후보). [nearCenterFirst]보다 앞선다.
     */
    fun findActiveInBbox(
        bbox: BoundingBox,
        categoryCode: String?,
        limit: Int,
        excludedRawCategories: Set<String> = emptySet(),
        onlyRawCategories: Set<String>? = null,
        nearCenterFirst: Boolean = false,
        spreadOverGrid: Boolean = false,
    ): List<PlaceSummary>
}
