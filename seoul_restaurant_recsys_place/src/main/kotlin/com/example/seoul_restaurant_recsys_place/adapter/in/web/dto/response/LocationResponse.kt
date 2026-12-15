package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.LocationResult

data class LocationSearchResponse(val items: List<LocationResponse>)

/** [place]는 type 이 PLACE 일 때만 목록 응답과 같은 모양으로, 아니면 null. */
data class LocationResponse(
    val type: String,
    val title: String,
    val subtitle: String?,
    val lat: Double,
    val lng: Double,
    val place: PlaceResponse?,
) {
    companion object {
        fun from(result: LocationResult) = LocationResponse(
            type = result.type.name,
            title = result.title,
            subtitle = result.subtitle,
            lat = result.lat,
            lng = result.lng,
            place = result.place?.let(PlaceResponse::from),
        )
    }
}
