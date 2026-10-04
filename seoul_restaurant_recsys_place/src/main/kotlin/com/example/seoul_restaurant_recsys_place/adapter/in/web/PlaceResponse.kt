package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

data class PlaceListResponse(val items: List<PlaceResponse>)

data class PlaceResponse(
    val id: Long,
    val name: String,
    val category: String,
    val lat: Double,
    val lng: Double,
    val reviewCount: Int,
    val ratingAvg: Double?,
) {
    companion object {
        fun from(place: PlaceSummary) = PlaceResponse(
            id = place.id,
            name = place.name,
            category = place.category,
            lat = place.lat,
            lng = place.lng,
            reviewCount = place.reviewCount,
            ratingAvg = place.ratingAvg,
        )
    }
}
