package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.service.CreateReviewService
import com.example.seoul_restaurant_recsys_place.application.service.ReviewWriteFollowUp
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

class CreateReviewServiceTest {
    private val calls = mutableListOf<String>()
    private val now = Instant.parse("2026-12-25T03:00:00Z")
    private val clock = Clock.fixed(now, ZoneOffset.UTC)
    private val publisher = FakePublisher(calls)
    private val tiles = FakeTileCache(calls)
    private val command = CreateReviewCommand(userId = 42, restaurantId = 913, review = NewReview.of(5, "맛있어요"))

    private fun service(port: FakeWritePort, pub: FakePublisher = publisher, cache: FakeTileCache = tiles) =
        CreateReviewService(port, ReviewWriteFollowUp(pub, cache, clock))

    @Test
    fun `첫 일기는 저장한 뒤 반영 별점을 발행하고 타일을 비운다`() {
        val diary = service(FakeWritePort(calls, before = null, after = 5)).create(command)

        assertEquals(listOf("create", "publish", "evict"), calls)
        assertEquals(VisitRatingChanged(publisher.events.single().eventId, now, 42, 913, 5), publisher.events.single())
        assertEquals(listOf(Tile.invalidationTargets(LNG, LAT)), tiles.evictions)
        assertEquals("맛있어요", diary.content)
    }

    @Test
    fun `반영 별점이 그대로인 옛 일기는 발행하지 않는다`() {
        service(FakeWritePort(calls, before = 4, after = 4)).create(command)

        assertTrue(publisher.events.isEmpty())
        assertEquals(listOf("create", "evict"), calls)
    }

    @Test
    fun `두 번 발행하면 eventId가 다르다`() {
        val s = service(FakeWritePort(calls, before = null, after = 5))
        s.create(command)
        s.create(command)
        assertNotEquals(publisher.events[0].eventId, publisher.events[1].eventId)
    }

    @Test
    fun `발행이나 무효화가 실패해도 일기를 돌려준다`() {
        val diary = service(
            FakeWritePort(calls), FakePublisher(calls, IllegalStateException("redis down")), FakeTileCache(calls, IllegalStateException("x")),
        ).create(command)

        assertEquals(17, diary.id)
        assertEquals(listOf("create", "publish", "evict"), calls)
    }

    @Test
    fun `저장이 실패하면 그대로 전파되고 발행도 무효화도 없다`() {
        val failure = RestaurantNotFoundException(913)
        assertSame(failure, assertFailsWith<RestaurantNotFoundException> { service(FakeWritePort(calls, failure = failure)).create(command) })
        assertEquals(listOf("create"), calls)
    }

    @Test
    fun `입력 그대로 저장 port에 넘긴다`() {
        val port = FakeWritePort(calls)
        val input = NewReview.of(5, null, listOf("SOLO", "VALUE"))
        service(port).create(command.copy(review = input))
        assertSame(input, port.lastNew)
        assertEquals(setOf(ReviewTag.SOLO, ReviewTag.VALUE), port.lastNew!!.tags)
    }
}
