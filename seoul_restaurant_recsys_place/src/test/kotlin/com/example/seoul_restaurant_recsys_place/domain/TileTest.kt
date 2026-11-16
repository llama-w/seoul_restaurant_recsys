package com.example.seoul_restaurant_recsys_place.domain

import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class TileTest {

    private fun BoundingBox.contains(lng: Double, lat: Double) =
        lng in minLng..maxLng && lat in minLat..maxLat

    @Test
    fun `z0 타일은 메르카토르 전체 범위`() {
        val bbox = Tile(0, 0, 0).toBoundingBox()

        assertEquals(-180.0, bbox.minLng, 1e-4)
        assertEquals(-85.0511, bbox.minLat, 1e-4)
        assertEquals(180.0, bbox.maxLng, 1e-4)
        assertEquals(85.0511, bbox.maxLat, 1e-4)
    }

    @Test
    fun `서울시청은 z16에서 (55883, 25378)이고 그 타일 bbox가 좌표를 포함한다`() {
        val tile = Tile.containing(126.9780, 37.5665, 16)

        assertEquals(Tile(16, 55883, 25378), tile)
        assertTrue(tile.toBoundingBox().contains(126.9780, 37.5665))
    }

    @Test
    fun `임의 좌표의 포함 타일 bbox는 항상 그 좌표를 포함한다`() {
        val random = Random(42)
        repeat(2000) {
            val lng = random.nextDouble(-179.9, 179.9)
            val lat = random.nextDouble(-85.0, 85.0)
            for (z in Tile.MIN_ZOOM..Tile.MAX_ZOOM) {
                val tile = Tile.containing(lng, lat, z)
                assertTrue(tile.toBoundingBox().contains(lng, lat), "($lng, $lat) z=$z -> $tile")
            }
        }
    }

    @Test
    fun `인접 타일의 동쪽 경계는 다음 타일의 서쪽 경계와 같다`() {
        val west = Tile(16, 55883, 25378).toBoundingBox()
        val east = Tile(16, 55884, 25378).toBoundingBox()
        val south = Tile(16, 55883, 25379).toBoundingBox()

        assertEquals(west.maxLng, east.minLng)
        assertEquals(west.minLat, south.maxLat)
    }

    @Test
    fun `API 범위 밖 z와 범위 밖 x, y는 검증 오류`() {
        listOf(
            Triple(12, 0, 0),
            Triple(19, 0, 0),
            Triple(16, -1, 0),
            Triple(16, 1 shl 16, 0),
            Triple(16, 0, 1 shl 16),
            Triple(16, 0, -1),
        ).forEach { (z, x, y) ->
            assertFailsWith<InvalidTileException>("$z/$x/$y") { Tile.of(z, x, y) }
        }
    }

    @Test
    fun `API 범위 경계값은 통과`() {
        assertEquals(Tile(13, 0, 0), Tile.of(13, 0, 0))
        val max = (1 shl 18) - 1
        assertEquals(Tile(18, max, max), Tile.of(18, max, max))
    }

    @Test
    fun `무효화 대상은 z 13~18 각각 하나씩 6개이고 모두 좌표를 포함한다`() {
        val tiles = Tile.invalidationTargets(126.9780, 37.5665)

        assertEquals((13..18).toList(), tiles.map { it.z })
        assertTrue(tiles.all { it.toBoundingBox().contains(126.9780, 37.5665) })
        assertEquals(Tile(16, 55883, 25378), tiles.single { it.z == 16 })
    }
}
