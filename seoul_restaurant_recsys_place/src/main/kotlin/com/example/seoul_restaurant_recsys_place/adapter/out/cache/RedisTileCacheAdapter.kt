package com.example.seoul_restaurant_recsys_place.adapter.out.cache

import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCacheUnavailableException
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import org.slf4j.LoggerFactory
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.stereotype.Component
import tools.jackson.core.type.TypeReference
import tools.jackson.databind.json.JsonMapper
import java.time.Duration

/**
 * 타일 캐시 (Redis). 키 `place:tile:v2:{z}:{x}:{y}`, 값은 [PlaceSummary] 목록 JSON.
 * 응답 항목 형식이 바뀌면 버전을 올려 옛 값을 자연 만료시킨다 (v2: 2026-12-11 `roadAddress` 추가).
 * Redis 오류는 WARN 로그 후 [TileCacheUnavailableException]으로 바꿔 서비스가 우회(BYPASS)하게 한다.
 */
@Component
class RedisTileCacheAdapter(
    private val redis: StringRedisTemplate,
    private val jsonMapper: JsonMapper,
) : TileCachePort {

    private val log = LoggerFactory.getLogger(javaClass)

    override fun get(tile: Tile): List<PlaceSummary>? = guarded("get", tile.toString()) {
        redis.opsForValue().get(key(tile))?.let { jsonMapper.readValue(it, PLACES) }
    }

    override fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration) = guarded("put", tile.toString()) {
        redis.opsForValue().set(key(tile), jsonMapper.writeValueAsString(places), ttl)
    }

    override fun evict(tiles: List<Tile>) {
        if (tiles.isEmpty()) return
        guarded("evict", tiles.joinToString()) { redis.delete(tiles.map(::key)) }
    }

    private fun <T> guarded(operation: String, target: String, block: () -> T): T =
        try {
            block()
        } catch (e: Exception) {
            log.atWarn()
                .setMessage("tile cache unavailable")
                .addKeyValue("operation", operation)
                .addKeyValue("tiles", target)
                .addKeyValue("reason", "${e.javaClass.simpleName}: ${e.message}")
                .log()
            throw TileCacheUnavailableException("tile cache $operation failed", e)
        }

    companion object {
        private val PLACES = object : TypeReference<List<PlaceSummary>>() {}

        fun key(tile: Tile) = "place:tile:v2:${tile.z}:${tile.x}:${tile.y}"
    }
}
