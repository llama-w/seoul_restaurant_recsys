package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetTileUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.TileResult
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.TileCacheResult
import java.time.Duration

/** 타일 안 영업 중 음식점(인기순 상위 100)을 캐시에서, 없으면 DB에서 읽어 캐시한다. 캐시 장애는 DB로 우회한다. */
class GetTileService(
    private val placeQueryPort: PlaceQueryPort,
    private val tileCachePort: TileCachePort,
) : GetTileUseCase {

    override fun get(tile: Tile): TileResult {
        val cached = try {
            tileCachePort.get(tile)
        } catch (_: Exception) {
            // 캐시는 성능용이다. 장애가 조회 장애가 되지 않게 DB 결과로 응답하고 저장은 시도하지 않는다 (어댑터가 WARN 로그)
            return TileResult(tile, query(tile), TileCacheResult.BYPASS)
        }
        if (cached != null) return TileResult(tile, cached, TileCacheResult.HIT)

        val places = query(tile)
        try {
            tileCachePort.put(tile, places, TTL) // 빈 타일도 저장한다 (빈 바다·산 반복 조회 방지)
        } catch (_: Exception) {
            // 저장 실패는 응답에 영향이 없다
        }
        return TileResult(tile, places, TileCacheResult.MISS)
    }

    private fun query(tile: Tile): List<PlaceSummary> = placeQueryPort.findActiveInBbox(tile.toBoundingBox(), null, LIMIT)

    companion object {
        const val LIMIT = 100
        val TTL: Duration = Duration.ofSeconds(600)
    }
}
