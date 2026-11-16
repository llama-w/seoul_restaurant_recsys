package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

class NewReviewTest {

    @Test
    fun `rating 0, 6, null은 검증 오류`() {
        listOf(0, 6, null, -1).forEach { rating ->
            assertFailsWith<InvalidReviewException>("rating=$rating") { NewReview.of(rating, null) }
        }
    }

    @Test
    fun `rating 1과 5는 통과`() {
        assertEquals(1, NewReview.of(1, null).rating)
        assertEquals(5, NewReview.of(5, null).rating)
    }

    @Test
    fun `content는 앞뒤 공백을 제거한다`() {
        assertEquals("맛있어요", NewReview.of(5, "  맛있어요  ").content)
    }

    @Test
    fun `공백뿐이거나 빈 content는 null`() {
        assertNull(NewReview.of(5, "   ").content)
        assertNull(NewReview.of(5, "").content)
        assertNull(NewReview.of(5, null).content)
    }

    @Test
    fun `content는 공백 제거 후 1000자까지 허용하고 1001자는 검증 오류`() {
        assertEquals(1000, NewReview.of(5, "가".repeat(1000)).content!!.length)
        assertEquals(1000, NewReview.of(5, "  " + "가".repeat(1000) + "  ").content!!.length)
        assertFailsWith<InvalidReviewException> { NewReview.of(5, "가".repeat(1001)) }
    }
}
