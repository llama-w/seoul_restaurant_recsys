package com.example.seoul_restaurant_recsys_place.domain

import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.sinh
import kotlin.math.tan

class InvalidTileException(message: String) : RuntimeException(message)

/** 타일 캐시 결과: 캐시 적중, 미스(DB 조회 후 저장), 우회(캐시 장애로 DB만 조회). */
enum class TileCacheResult { HIT, MISS, BYPASS }

/**
 * 웹 메르카토르 슬리피맵(XYZ, 원점 좌상단) 타일. `0 ≤ x, y < 2^z`.
 * API가 받는 범위(z 13~18)는 [of]에서 검사한다.
 */
data class Tile(val z: Int, val x: Int, val y: Int) {

    init {
        if (z !in 0..MAX_ZOOM) throw InvalidTileException("z는 0~$MAX_ZOOM 사이여야 합니다.")
        val n = 1 shl z
        if (x !in 0 until n || y !in 0 until n) throw InvalidTileException("x, y는 0 이상 2^z 미만이어야 합니다.")
    }

    /** 서쪽·북쪽 경계는 (x, y), 동쪽·남쪽은 (x+1, y+1). */
    fun toBoundingBox(): BoundingBox =
        BoundingBox(
            minLng = lngOf(x, z),
            minLat = latOf(y + 1, z),
            maxLng = lngOf(x + 1, z),
            maxLat = latOf(y, z),
        )

    companion object {
        const val MIN_ZOOM = 13
        const val MAX_ZOOM = 18

        /** API 입력 검증: z 13~18, `0 ≤ x, y < 2^z`. */
        fun of(z: Int, x: Int, y: Int): Tile {
            if (z !in MIN_ZOOM..MAX_ZOOM) throw InvalidTileException("z는 $MIN_ZOOM~$MAX_ZOOM 사이여야 합니다.")
            return Tile(z, x, y)
        }

        /** 좌표를 포함하는 z 타일. 경계 위의 점은 동쪽·남쪽 타일로 간다 (bbox는 경계를 포함하므로 양쪽 모두에 보인다). */
        fun containing(lng: Double, lat: Double, z: Int): Tile {
            val n = 1 shl z
            val latRad = Math.toRadians(lat)
            val x = floor((lng + 180.0) / 360.0 * n).toInt().coerceIn(0, n - 1)
            val y = floor((1.0 - ln(tan(latRad) + 1.0 / cos(latRad)) / PI) / 2.0 * n).toInt().coerceIn(0, n - 1)
            return Tile(z, x, y)
        }

        /** 리뷰 등록 시 지울 타일: 좌표를 포함하는 z 13~18 타일 하나씩. */
        fun invalidationTargets(lng: Double, lat: Double): List<Tile> =
            (MIN_ZOOM..MAX_ZOOM).map { containing(lng, lat, it) }

        private fun lngOf(x: Int, z: Int): Double = x.toDouble() / (1 shl z) * 360.0 - 180.0

        private fun latOf(y: Int, z: Int): Double = Math.toDegrees(atan(sinh(PI * (1.0 - 2.0 * y / (1 shl z)))))
    }
}
