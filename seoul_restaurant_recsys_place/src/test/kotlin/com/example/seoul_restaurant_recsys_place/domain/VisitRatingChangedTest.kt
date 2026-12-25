package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class VisitRatingChangedTest {
    private val id = UUID.fromString("5b0c6a2e-8f1d-4c3a-9b7e-2d4f6a8c1e30")
    private val at = Instant.parse("2026-12-25T03:12:45Z")
    private val review = Review(17, 913, 42, 4, null, at, 127.0, 37.5, java.time.LocalDate.of(2026, 12, 20), Visibility.PRIVATE, emptyList())

    @Test
    fun `반영 별점이 같으면 이벤트가 없다`() {
        assertNull(VisitRatingChanged.of(id, at, ReviewWrite(review, ratingBefore = 4, ratingAfter = 4)))
        assertNull(VisitRatingChanged.of(id, at, ReviewWrite(review, ratingBefore = null, ratingAfter = null)))
    }

    @Test
    fun `첫 일기와 마지막 삭제는 이벤트다`() {
        assertEquals(
            VisitRatingChanged(id, at, userId = 42, restaurantId = 913, rating = 5),
            VisitRatingChanged.of(id, at, ReviewWrite(review, ratingBefore = null, ratingAfter = 5)),
        )
        assertNull(VisitRatingChanged.of(id, at, ReviewWrite(review, ratingBefore = 3, ratingAfter = null))!!.rating)
    }
}
