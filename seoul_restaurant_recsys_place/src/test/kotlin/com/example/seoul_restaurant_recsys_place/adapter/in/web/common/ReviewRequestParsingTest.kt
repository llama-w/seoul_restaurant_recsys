package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import com.example.seoul_restaurant_recsys_place.domain.InvalidReviewException
import com.example.seoul_restaurant_recsys_place.domain.Visibility
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import tools.jackson.databind.json.JsonMapper

class ReviewRequestParsingTest {
    private val json = JsonMapper()
    private val today = LocalDate.of(2026, 12, 25)

    @Test
    fun `쓰기 본문에서 간 날짜와 공개 여부를 읽는다`() {
        val review = parseNewReview(json, """{"rating":4,"visitedOn":"2026-12-01","visibility":"PUBLIC"}""", today)
        assertEquals(LocalDate.of(2026, 12, 1), review.visitedOn)
        assertEquals(Visibility.PUBLIC, review.visibility)
    }

    @Test
    fun `쓰기 본문의 visitedOn이 문자열이 아니면 오류`() {
        assertFailsWith<InvalidReviewException> { parseNewReview(json, """{"rating":4,"visitedOn":20261201}""", today) }
        assertFailsWith<InvalidReviewException> { parseNewReview(json, """{"rating":4,"visibility":1}""", today) }
    }

    @Test
    fun `고치기 본문의 content는 없음과 null을 구분한다`() {
        assertFalse(parseReviewPatch(json, """{"rating":3}""", today).contentGiven)
        val cleared = parseReviewPatch(json, """{"content":null}""", today)
        assertTrue(cleared.contentGiven)
        assertNull(cleared.content)
    }

    @Test
    fun `빈 객체는 아무것도 바꾸지 않는 고치기다`() {
        val p = parseReviewPatch(json, "{}", today)
        assertNull(p.rating); assertFalse(p.contentGiven); assertNull(p.tags); assertNull(p.visitedOn); assertNull(p.visibility)
    }

    @Test
    fun `고치기 본문의 잘못된 타입은 오류`() {
        listOf("""{"rating":"5"}""", """{"rating":null}""", """{"tags":"SOLO"}""", "[]", "", "nope").forEach { body ->
            assertFailsWith<InvalidReviewException>("body=$body") { parseReviewPatch(json, body, today) }
        }
    }
}
