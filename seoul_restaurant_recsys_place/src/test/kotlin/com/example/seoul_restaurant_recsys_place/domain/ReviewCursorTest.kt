package com.example.seoul_restaurant_recsys_place.domain

import java.time.LocalDate
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

class ReviewCursorTest {
    private fun b64(s: String) = Base64.getUrlEncoder().withoutPadding().encodeToString(s.toByteArray())

    @Test
    fun `encode한 커서를 decode하면 같은 값이다`() {
        val cursor = ReviewCursor(LocalDate.of(2026, 12, 1), 17)
        assertEquals(cursor, ReviewCursor.decode(cursor.encode()))
    }

    @Test
    fun `깨진 커서는 InvalidCursorException`() {
        listOf("%%", b64("x:1"), b64("2026-12-01:-1"), b64("2026-12-01"), b64("2026-12-01:1:2"), "").forEach { raw ->
            assertFailsWith<InvalidCursorException>("raw=$raw") { ReviewCursor.decode(raw) }
        }
    }

    @Test
    fun `null이면 첫 쪽이다`() {
        assertNull(ReviewCursor.decode(null))
    }
}
