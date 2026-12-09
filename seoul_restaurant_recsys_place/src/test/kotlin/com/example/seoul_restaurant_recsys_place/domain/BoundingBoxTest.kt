package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class BoundingBoxTest {

    @Test
    fun `유효한 좌표로 생성된다`() {
        val bbox = BoundingBox(126.9, 37.5, 127.1, 37.6)

        assertEquals(126.9, bbox.minLng)
        assertEquals(37.5, bbox.minLat)
        assertEquals(127.1, bbox.maxLng)
        assertEquals(37.6, bbox.maxLat)
    }

    @Test
    fun `경도와 위도의 한계값은 허용된다`() {
        BoundingBox(-180.0, -90.0, 180.0, 90.0)
    }

    @Test
    fun `최소값이 최대값보다 크거나 같으면 실패한다`() {
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(127.1, 37.5, 126.9, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.6, 127.1, 37.5) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.5, 126.9, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.5, 127.1, 37.5) }
    }

    @Test
    fun `경도 위도 범위를 벗어나면 실패한다`() {
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(-180.1, 37.5, 127.1, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.5, 180.1, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, -90.1, 127.1, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.5, 127.1, 90.1) }
    }

    @Test
    fun `NaN이나 무한대는 실패한다`() {
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(Double.NaN, 37.5, 127.1, 37.6) }
        assertFailsWith<InvalidBoundingBoxException> { BoundingBox(126.9, 37.5, Double.POSITIVE_INFINITY, 37.6) }
    }
}
