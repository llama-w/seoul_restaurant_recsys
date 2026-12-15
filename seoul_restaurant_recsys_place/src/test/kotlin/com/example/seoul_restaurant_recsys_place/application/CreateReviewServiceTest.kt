package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.service.CreateReviewService
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.Tile
import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

class CreateReviewServiceTest {

    private val calls = mutableListOf<String>()
    private val createdAt = Instant.parse("2026-11-16T03:12:45Z")

    private inner class FakeWritePort(private val failure: RuntimeException? = null) : ReviewWritePort {
        var nextId = 17L
        var lastTags: Set<ReviewTag>? = null

        override fun create(userId: Long, restaurantId: Long, rating: Int, content: String?, tags: Set<ReviewTag>): Review {
            calls += "create"
            lastTags = tags
            failure?.let { throw it }
            return Review(nextId++, restaurantId, userId, rating, content, createdAt, LNG, LAT)
        }
    }

    private inner class FakePublisher(private val failure: RuntimeException? = null) : ReviewEventPublisher {
        val events = mutableListOf<ReviewCreated>()

        override fun publish(event: ReviewCreated) {
            calls += "publish"
            failure?.let { throw it }
            events += event
        }
    }

    private inner class FakeTileCache(private val failure: RuntimeException? = null) : TileCachePort {
        val evictions = mutableListOf<List<Tile>>()
        override fun get(tile: Tile): List<PlaceSummary>? = null
        override fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration) = Unit
        override fun evict(tiles: List<Tile>) {
            calls += "evict"
            evictions += tiles
            failure?.let { throw it }
        }
    }

    private val tileCache = FakeTileCache()

    private val command = CreateReviewCommand(userId = 42, restaurantId = 913, review = NewReview.of(5, "맛있어요"))

    @Test
    fun `저장 후에 발행하고 이벤트 필드가 저장 결과와 같다`() {
        val publisher = FakePublisher()
        val service = CreateReviewService(FakeWritePort(), publisher, tileCache)

        val review = service.create(command)

        assertEquals(listOf("create", "publish", "evict"), calls)
        assertEquals(Review(17, 913, 42, 5, "맛있어요", createdAt, LNG, LAT), review)
        val event = publisher.events.single()
        assertEquals(review.id, event.reviewId)
        assertEquals(review.userId, event.userId)
        assertEquals(review.restaurantId, event.restaurantId)
        assertEquals(review.rating, event.rating)
        assertEquals(review.createdAt, event.occurredAt)
    }

    @Test
    fun `두 번 등록하면 eventId가 다르다`() {
        val publisher = FakePublisher()
        val service = CreateReviewService(FakeWritePort(), publisher, tileCache)

        service.create(command)
        service.create(command.copy(restaurantId = 914))

        assertNotEquals(publisher.events[0].eventId, publisher.events[1].eventId)
    }

    @Test
    fun `저장이 RestaurantNotFound나 DuplicateReview를 던지면 그대로 전파되고 발행하지 않는다`() {
        listOf(RestaurantNotFoundException(913), DuplicateReviewException(42, 913)).forEach { failure ->
            calls.clear()
            val publisher = FakePublisher()
            val service = CreateReviewService(FakeWritePort(failure), publisher, tileCache)

            val thrown = assertFailsWith<RuntimeException> { service.create(command) }

            assertSame(failure, thrown)
            assertEquals(listOf("create"), calls)
            assertTrue(publisher.events.isEmpty())
        }
    }

    @Test
    fun `발행이 예외를 던져도 저장 결과를 반환한다`() {
        val service = CreateReviewService(FakeWritePort(), FakePublisher(IllegalStateException("broker down")), tileCache)

        val review = service.create(command)

        assertEquals(17, review.id)
        assertEquals(listOf("create", "publish", "evict"), calls)
    }

    @Test
    fun `등록 후 음식점 좌표의 z13~18 타일 6개로 무효화를 1회 호출한다`() {
        CreateReviewService(FakeWritePort(), FakePublisher(), tileCache).create(command)

        assertEquals(listOf(Tile.invalidationTargets(LNG, LAT)), tileCache.evictions)
        assertEquals(6, tileCache.evictions.single().size)
    }

    @Test
    fun `무효화가 예외여도 등록 결과는 성공`() {
        val failing = FakeTileCache(IllegalStateException("redis down"))

        val review = CreateReviewService(FakeWritePort(), FakePublisher(), failing).create(command)

        assertEquals(17, review.id)
        assertEquals(1, failing.evictions.size)
    }

    @Test
    fun `저장이 실패하면 무효화하지 않는다`() {
        assertFailsWith<RestaurantNotFoundException> {
            CreateReviewService(FakeWritePort(RestaurantNotFoundException(913)), FakePublisher(), tileCache).create(command)
        }
        assertTrue(tileCache.evictions.isEmpty())
    }

    @Test
    fun `고른 버튼을 리뷰와 함께 저장 port에 넘긴다`() {
        val port = FakeWritePort()

        CreateReviewService(port, FakePublisher(), tileCache)
            .create(command.copy(review = NewReview.of(5, null, listOf("SOLO", "VALUE"))))

        assertEquals(setOf(ReviewTag.SOLO, ReviewTag.VALUE), port.lastTags)
    }

    @Test
    fun `버튼 유무만 다르면 발행하는 리뷰 이벤트가 같다 (eventId 제외)`() {
        val publisher = FakePublisher()
        val service = CreateReviewService(FakeWritePort().apply { nextId = 17 }, publisher, tileCache)
        val other = CreateReviewService(FakeWritePort().apply { nextId = 17 }, publisher, tileCache)

        service.create(command.copy(review = NewReview.of(5, "맛있어요", listOf("SOLO", "CLEAN"))))
        other.create(command)

        val (tagged, plain) = publisher.events
        assertEquals(tagged.copy(eventId = plain.eventId), plain)
    }

    private companion object {
        const val LNG = 126.9780
        const val LAT = 37.5665
    }
}
