package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import java.time.Duration

/** 캐시 저장소에 연결할 수 없거나 응답이 늦다. */
class TileCacheUnavailableException(message: String, cause: Throwable? = null) : RuntimeException(message, cause)

interface TileCachePort {
    /** 캐시된 타일 결과. 없으면 null (빈 목록은 "빈 타일" 캐시). 장애면 [TileCacheUnavailableException]. */
    fun get(tile: Tile): List<PlaceSummary>?

    fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration)

    fun evict(tiles: List<Tile>)
}
