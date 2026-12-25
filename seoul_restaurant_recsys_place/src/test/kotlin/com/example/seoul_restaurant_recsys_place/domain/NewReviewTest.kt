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

    @Test
    fun `content 길이는 유니코드 코드 포인트 기준이라 이모지 1000개는 통과하고 1001개는 오류`() {
        val emoji = "😀" // UTF-16 두 글자(서로게이트 쌍)지만 코드 포인트 1개
        assertEquals(1000, NewReview.of(5, emoji.repeat(1000)).content!!.codePointCount(0, 2000))
        assertFailsWith<InvalidReviewException> { NewReview.of(5, emoji.repeat(1001)) }
    }
}

class VisitDiaryNewReviewTest {
    private val today = java.time.LocalDate.of(2026, 12, 25)

    @Test
    fun `간 날짜와 공개 여부를 생략하면 오늘과 PRIVATE`() {
        val review = NewReview.of(4, null, today = today)
        assertEquals(today, review.visitedOn)
        assertEquals(Visibility.PRIVATE, review.visibility)
    }

    @Test
    fun `내일, 1999-12-31, 13월, 모르는 공개 값은 검증 오류`() {
        listOf("2026-12-26", "1999-12-31", "2026-13-01", "26-12-01", "").forEach { d ->
            assertFailsWith<InvalidReviewException>("visitedOn=$d") { NewReview.of(4, null, visitedOn = d, today = today) }
        }
        assertFailsWith<InvalidReviewException> { NewReview.of(4, null, visibility = "FRIENDS", today = today) }
    }

    @Test
    fun `2000-01-01과 오늘은 통과하고 PUBLIC을 받는다`() {
        assertEquals(java.time.LocalDate.of(2000, 1, 1), NewReview.of(4, null, visitedOn = "2000-01-01", today = today).visitedOn)
        assertEquals(today, NewReview.of(4, null, visitedOn = "2026-12-25", today = today).visitedOn)
        assertEquals(Visibility.PUBLIC, NewReview.of(4, null, visibility = "PUBLIC", today = today).visibility)
    }
}
