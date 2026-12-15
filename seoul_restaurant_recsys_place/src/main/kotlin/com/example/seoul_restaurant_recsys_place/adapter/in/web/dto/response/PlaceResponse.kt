package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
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
    val roadAddress: String?,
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
            roadAddress = place.roadAddress,
        )
    }
}

data class PlaceRecommendResponse(val strategy: String, val items: List<PlaceResponse>) {
    companion object {
        fun from(result: RecommendPlacesResult) = PlaceRecommendResponse(
            strategy = result.strategy.name.lowercase(),
            items = result.items.map(PlaceResponse::from),
        )
    }
}
