package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewNotFoundException
import com.example.seoul_restaurant_recsys_place.application.service.EditReviewService
import com.example.seoul_restaurant_recsys_place.application.service.ReviewWriteFollowUp
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import java.time.Clock
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class EditReviewServiceTest {
    private val calls = mutableListOf<String>()
    private val clock = Clock.fixed(Instant.parse("2026-12-25T03:00:00Z"), ZoneOffset.UTC)
    private val publisher = FakePublisher(calls)
    private val tiles = FakeTileCache(calls)
    private val today = LocalDate.of(2026, 12, 25)
    private val empty = ReviewPatch.of(null, false, null, null, null, null, today)

    private fun service(port: FakeWritePort) = EditReviewService(port, ReviewWriteFollowUp(publisher, tiles, clock))

    @Test
    fun `빈 고치기는 그대로 넘기고 반영 별점이 같으니 발행하지 않는다`() {
        val port = FakeWritePort(calls, before = 4, after = 4)
        service(port).update(42, 17, empty)

        assertEquals(empty, port.lastPatch)
        assertTrue(publisher.events.isEmpty())
    }

    @Test
    fun `반영 별점이 바뀐 고치기는 새 별점을 발행한다`() {
        service(FakeWritePort(calls, before = 5, after = 2)).update(42, 17, empty.copy(visitedOn = LocalDate.of(2026, 11, 1)))

        assertEquals(2, publisher.events.single().rating)
    }

    @Test
    fun `마지막 일기를 지우면 rating null을 발행한다`() {
        service(FakeWritePort(calls, before = 3, after = null)).delete(42, 17)

        assertEquals(listOf("delete", "publish", "evict"), calls)
        assertNull(publisher.events.single().rating)
    }

    @Test
    fun `없거나 남의 일기는 ReviewNotFound를 그대로 던지고 아무것도 하지 않는다`() {
        val port = FakeWritePort(calls, failure = ReviewNotFoundException(17))
        assertFailsWith<ReviewNotFoundException> { service(port).delete(42, 17) }
        assertFailsWith<ReviewNotFoundException> { service(port).update(42, 17, empty) }
        assertEquals(listOf("delete", "update"), calls)
    }
}
