package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.service.GetTileService
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.TileCacheResult
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals

class GetTileServiceTest {

    private val tile = Tile(16, 55883, 25378)
    private val places = listOf(PlaceSummary(101, "예시식당", "KOREAN", 37.5665, 126.978, 120, 4.35))

    private class FakeQuery(private val result: List<PlaceSummary>) : PlaceQueryPort {
        val calls = mutableListOf<Triple<BoundingBox, String?, Int>>()
        override fun categoryExists(code: String) = true
        override fun findActiveInBbox(
            bbox: BoundingBox,
            categoryCode: String?,
            limit: Int,
            excludedRawCategories: Set<String>,
            onlyRawCategories: Set<String>?,
            nearCenterFirst: Boolean,
            spreadOverGrid: Boolean,
        ): List<PlaceSummary> {
            calls += Triple(bbox, categoryCode, limit)
            return result
        }
    }

    private class FakeCache(
        var stored: MutableMap<Tile, List<PlaceSummary>> = mutableMapOf(),
        val getFailure: RuntimeException? = null,
        val putFailure: RuntimeException? = null,
    ) : TileCachePort {
        val puts = mutableListOf<Pair<Tile, Duration>>()
        override fun get(tile: Tile): List<PlaceSummary>? {
            getFailure?.let { throw it }
            return stored[tile]
        }

        override fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration) {
            puts += tile to ttl
            putFailure?.let { throw it }
            stored[tile] = places
        }

        override fun evict(tiles: List<Tile>) {
            tiles.forEach { stored.remove(it) }
        }
    }

    @Test
    fun `캐시 미스면 타일 bbox로 인기순 100개를 조회해 TTL 600초로 저장하고 MISS`() {
        val query = FakeQuery(places)
        val cache = FakeCache()

        val result = GetTileService(query, cache).get(tile)

        assertEquals(listOf(Triple<BoundingBox, String?, Int>(tile.toBoundingBox(), null, 100)), query.calls)
        assertEquals(listOf(tile to Duration.ofSeconds(600)), cache.puts)
        assertEquals(TileCacheResult.MISS, result.cache)
        assertEquals(places, result.places)
        assertEquals(tile, result.tile)
    }

    @Test
    fun `캐시 적중이면 DB를 조회하지 않고 HIT`() {
        val query = FakeQuery(emptyList())
        val cache = FakeCache(mutableMapOf(tile to places))

        val result = GetTileService(query, cache).get(tile)

        assertEquals(0, query.calls.size)
        assertEquals(TileCacheResult.HIT, result.cache)
        assertEquals(places, result.places)
    }

    @Test
    fun `빈 결과도 캐시한다`() {
        val cache = FakeCache()

        GetTileService(FakeQuery(emptyList()), cache).get(tile)

        assertEquals(emptyList<PlaceSummary>(), cache.stored[tile])
    }

    @Test
    fun `캐시 조회가 실패하면 DB 결과로 BYPASS이고 저장하지 않는다`() {
        val query = FakeQuery(places)
        val cache = FakeCache(getFailure = IllegalStateException("redis down"))

        val result = GetTileService(query, cache).get(tile)

        assertEquals(TileCacheResult.BYPASS, result.cache)
        assertEquals(places, result.places)
        assertEquals(1, query.calls.size)
        assertEquals(0, cache.puts.size)
    }

    @Test
    fun `캐시 저장이 실패해도 조회 결과로 MISS`() {
        val cache = FakeCache(putFailure = IllegalStateException("redis down"))

        val result = GetTileService(FakeQuery(places), cache).get(tile)

        assertEquals(TileCacheResult.MISS, result.cache)
        assertEquals(places, result.places)
    }
}
