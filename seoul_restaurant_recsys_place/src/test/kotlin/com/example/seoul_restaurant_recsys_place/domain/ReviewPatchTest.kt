package com.example.seoul_restaurant_recsys_place.domain

import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ReviewPatchTest {
    private val today = LocalDate.of(2026, 12, 25)

    private fun patch(
        rating: Int? = null, contentGiven: Boolean = false, content: String? = null,
        tags: List<String>? = null, visitedOn: String? = null, visibility: String? = null,
    ) = ReviewPatch.of(rating, contentGiven, content, tags, visitedOn, visibility, today)

    @Test
    fun `content 키가 없으면 유지, null이나 공백이면 지운다`() {
        assertFalse(patch().contentGiven)
        listOf(null, "  ").forEach { c ->
            val p = patch(contentGiven = true, content = c)
            assertTrue(p.contentGiven)
            assertNull(p.content)
        }
        assertEquals("또 왔다", patch(contentGiven = true, content = " 또 왔다 ").content)
    }

    @Test
    fun `반영 별점에 닿는 것은 rating과 visitedOn뿐이다`() {
        assertFalse(patch(visibility = "PUBLIC").touchesRating)
        assertFalse(patch(contentGiven = true, content = "x", tags = listOf("SOLO")).touchesRating)
        assertTrue(patch(visitedOn = "2026-11-01").touchesRating)
        assertTrue(patch(rating = 3).touchesRating)
    }

    @Test
    fun `각 필드는 쓰기와 같은 규칙으로 검사한다`() {
        assertFailsWith<InvalidReviewException> { patch(rating = 6) }
        assertFailsWith<InvalidReviewException> { patch(visitedOn = "2026-12-26") }
        assertFailsWith<InvalidReviewException> { patch(visibility = "FRIENDS") }
        assertFailsWith<InvalidReviewException> { patch(tags = listOf("NOPE")) }
        assertFailsWith<InvalidReviewException> { patch(contentGiven = true, content = "가".repeat(1001)) }
        assertEquals(emptySet(), patch(tags = emptyList()).tags)
        assertNull(patch().tags)
    }
}
