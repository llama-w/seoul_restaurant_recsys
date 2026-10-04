package com.example.seoul_restaurant_recsys_place.domain

/** 지도에 표시할 음식점 조회 결과. */
data class PlaceSummary(
    val id: Long,
    val name: String,
    val category: String,
    val lat: Double,
    val lng: Double,
    val reviewCount: Int,
    val ratingAvg: Double?,
)
