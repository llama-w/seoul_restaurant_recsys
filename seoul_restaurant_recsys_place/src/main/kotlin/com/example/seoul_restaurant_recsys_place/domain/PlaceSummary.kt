package com.example.seoul_restaurant_recsys_place.domain

/**
 * 지도에 표시할 음식점 조회 결과. [roadAddress]는 도로명 주소(없으면 null, 지번으로 대신하지 않는다).
 * [rawCategory]는 공공데이터 소분류코드로 취향 반영에만 쓰고 응답에는 싣지 않는다.
 * [hasMenu]는 취향 추천 후보에서만 채우고 동점 순서에만 쓴다 (spec/features/place-menus.md).
 */
data class PlaceSummary(
    val id: Long,
    val name: String,
    val category: String,
    val lat: Double,
    val lng: Double,
    val reviewCount: Int,
    val ratingAvg: Double?,
    val roadAddress: String? = null,
    val rawCategory: String? = null,
    val hasMenu: Boolean = false,
)
