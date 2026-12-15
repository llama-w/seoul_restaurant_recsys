package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.FoodCatalog

data class FoodTypeResponse(val code: String, val name: String)

data class FoodTypeGroupResponse(val name: String, val items: List<FoodTypeResponse>)

/** [featured]: 처음 보여 줄 12개 음식 코드 (보여 줄 순서). */
data class FoodTypesResponse(val featured: List<String>, val groups: List<FoodTypeGroupResponse>) {
    companion object {
        fun from(catalog: FoodCatalog) = FoodTypesResponse(
            featured = catalog.featured,
            groups = catalog.groups.map { group ->
                FoodTypeGroupResponse(group.name, group.types.map { FoodTypeResponse(it.code, it.name) })
            },
        )
    }
}
