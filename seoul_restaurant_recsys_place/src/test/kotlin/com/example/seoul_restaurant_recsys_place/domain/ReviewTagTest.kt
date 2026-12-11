package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** 리뷰 선택 버튼 (spec/features/place-review-tags.md). */
class ReviewTagTest {

    @Test
    fun `버튼 코드는 5개다`() {
        assertEquals(listOf("SOLO", "GROUP", "VALUE", "WAITING", "CLEAN"), ReviewTag.entries.map { it.name })
    }

    @Test
    fun `tags 없이 만들면 빈 집합`() {
        assertEquals(emptySet(), NewReview.of(5, null).tags)
    }

    @Test
    fun `아는 코드는 그대로 받는다`() {
        assertEquals(setOf(ReviewTag.SOLO, ReviewTag.CLEAN), NewReview.of(5, null, listOf("SOLO", "CLEAN")).tags)
    }

    @Test
    fun `같은 코드 두 번이면 하나로 친다`() {
        assertEquals(setOf(ReviewTag.SOLO), NewReview.of(5, null, listOf("SOLO", "SOLO")).tags)
    }

    @Test
    fun `모르는 코드나 소문자는 InvalidReviewException`() {
        listOf(listOf("NOISY"), listOf("solo"), listOf("SOLO", ""), listOf(" SOLO")).forEach { tags ->
            assertFailsWith<InvalidReviewException>("tags=$tags") { NewReview.of(5, null, tags) }
        }
    }

    @Test
    fun `개수는 많은 순, 같으면 버튼 순서이고 0명은 뺀다`() {
        val ranked = ReviewTags.rank(
            mapOf(ReviewTag.CLEAN to 3, ReviewTag.SOLO to 8, ReviewTag.VALUE to 3, ReviewTag.WAITING to 0),
        )

        assertEquals(
            listOf(
                ReviewTagCount(ReviewTag.SOLO, 8),
                ReviewTagCount(ReviewTag.VALUE, 3),
                ReviewTagCount(ReviewTag.CLEAN, 3),
            ),
            ranked,
        )
    }

    @Test
    fun `기록이 없으면 빈 목록`() {
        assertEquals(emptyList(), ReviewTags.rank(emptyMap()))
    }
}
