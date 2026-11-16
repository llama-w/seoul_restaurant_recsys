package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.service.CreateReviewService
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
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

        override fun create(userId: Long, restaurantId: Long, rating: Int, content: String?): Review {
            calls += "create"
            failure?.let { throw it }
            return Review(nextId++, restaurantId, userId, rating, content, createdAt)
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

    private val command = CreateReviewCommand(userId = 42, restaurantId = 913, review = NewReview.of(5, "맛있어요"))

    @Test
    fun `저장 후에 발행하고 이벤트 필드가 저장 결과와 같다`() {
        val publisher = FakePublisher()
        val service = CreateReviewService(FakeWritePort(), publisher)

        val review = service.create(command)

        assertEquals(listOf("create", "publish"), calls)
        assertEquals(Review(17, 913, 42, 5, "맛있어요", createdAt), review)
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
        val service = CreateReviewService(FakeWritePort(), publisher)

        service.create(command)
        service.create(command.copy(restaurantId = 914))

        assertNotEquals(publisher.events[0].eventId, publisher.events[1].eventId)
    }

    @Test
    fun `저장이 RestaurantNotFound나 DuplicateReview를 던지면 그대로 전파되고 발행하지 않는다`() {
        listOf(RestaurantNotFoundException(913), DuplicateReviewException(42, 913)).forEach { failure ->
            calls.clear()
            val publisher = FakePublisher()
            val service = CreateReviewService(FakeWritePort(failure), publisher)

            val thrown = assertFailsWith<RuntimeException> { service.create(command) }

            assertSame(failure, thrown)
            assertEquals(listOf("create"), calls)
            assertTrue(publisher.events.isEmpty())
        }
    }

    @Test
    fun `발행이 예외를 던져도 저장 결과를 반환한다`() {
        val service = CreateReviewService(FakeWritePort(), FakePublisher(IllegalStateException("broker down")))

        val review = service.create(command)

        assertEquals(17, review.id)
        assertEquals(listOf("create", "publish"), calls)
    }
}
