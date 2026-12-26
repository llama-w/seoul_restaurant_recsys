package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCacheUnavailableException
import com.example.seoul_restaurant_recsys_place.application.port.out.UserDataPort
import com.example.seoul_restaurant_recsys_place.application.service.DeleteUserDataService
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals

class DeleteUserDataServiceTest {

    private val evicted = mutableListOf<List<Tile>>()
    private var cacheDown = false
    private val cache = object : TileCachePort {
        override fun get(tile: Tile): List<PlaceSummary>? = null
        override fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration) = Unit
        override fun evict(tiles: List<Tile>) {
            if (cacheDown) throw TileCacheUnavailableException("down")
            evicted += tiles
        }
    }
    private val deleted = mutableListOf<Long>()

    private fun service(vararg reviewed: Pair<Double, Double>) = DeleteUserDataService(
        object : UserDataPort {
            override fun deleteAll(userId: Long): List<Pair<Double, Double>> {
                deleted += userId
                return reviewed.toList()
            }
        },
        cache,
    )

    @Test
    fun `리뷰했던 음식점들의 타일을 겹치지 않게 지운다`() {
        val a = 127.0 to 37.55
        val b = 126.9 to 37.50

        service(a, a, b).delete(42)

        assertEquals(listOf(42L), deleted)
        val expected = (Tile.invalidationTargets(a.first, a.second) + Tile.invalidationTargets(b.first, b.second)).distinct()
        assertEquals(expected, evicted.single())
    }

    @Test
    fun `캐시가 죽어도 삭제는 성공한다`() {
        cacheDown = true

        service(127.0 to 37.55).delete(42)

        assertEquals(listOf(42L), deleted)
    }
}
