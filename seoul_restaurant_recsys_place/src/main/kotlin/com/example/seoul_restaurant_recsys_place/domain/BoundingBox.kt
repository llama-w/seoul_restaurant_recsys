package com.example.seoul_restaurant_recsys_place.domain

class InvalidBoundingBoxException(message: String) : RuntimeException(message)

/** SRID 4326 기준 지도 화면 범위 (경도, 위도 순서). */
data class BoundingBox(
    val minLng: Double,
    val minLat: Double,
    val maxLng: Double,
    val maxLat: Double,
) {
    init {
        val values = listOf(minLng, minLat, maxLng, maxLat)
        if (values.any { !it.isFinite() }) throw InvalidBoundingBoxException("bbox 값은 유한한 숫자여야 합니다.")
        if (minLng !in LNG_RANGE || maxLng !in LNG_RANGE) throw InvalidBoundingBoxException("경도는 -180~180 범위여야 합니다.")
        if (minLat !in LAT_RANGE || maxLat !in LAT_RANGE) throw InvalidBoundingBoxException("위도는 -90~90 범위여야 합니다.")
        if (minLng >= maxLng || minLat >= maxLat) throw InvalidBoundingBoxException("bbox의 최소값은 최대값보다 작아야 합니다.")
    }

    private companion object {
        val LNG_RANGE = -180.0..180.0
        val LAT_RANGE = -90.0..90.0
    }
}
