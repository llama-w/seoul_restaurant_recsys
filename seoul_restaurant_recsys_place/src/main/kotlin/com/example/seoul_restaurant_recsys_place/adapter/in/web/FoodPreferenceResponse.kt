package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.application.port.`in`.PreferenceView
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

data class PreferenceRequest(val likes: List<String>, val dislikes: List<String>)

data class PreferenceResponse(val onboarded: Boolean, val likes: List<String>, val dislikes: List<String>) {
    companion object {
        fun from(view: PreferenceView) = PreferenceResponse(view.onboarded, view.likes, view.dislikes)
    }
}
