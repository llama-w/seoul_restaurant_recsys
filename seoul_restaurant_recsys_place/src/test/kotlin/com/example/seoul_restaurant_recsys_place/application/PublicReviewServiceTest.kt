package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicReviewPort
import com.example.seoul_restaurant_recsys_place.application.service.PublicReviewService
import com.example.seoul_restaurant_recsys_place.domain.PublicReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PublicReviewServiceTest {

    private fun diary(id: Long, user: Long) = PublicReview(id, user, 4, "또 갈 곳", emptyList(), LocalDate.of(2026, 12, 1))

    private class FakePort(private val all: List<PublicReview>) : PublicReviewPort {
        override fun findPublic(restaurantId: Long, cursor: ReviewCursor?, limit: Int) = all.take(limit)
    }

    private class FakeNicknames(private val found: Map<Long, String>) : NicknamePort {
        var calls = 0
        override fun findNicknames(userIds: List<Long>): Map<Long, String> { calls++; return found.filterKeys { it in userIds } }
    }

    @Test
    fun `닉네임을 못 받은 작성자는 맛집러이고 닉네임은 한 번에 부른다`() {
        val nicknames = FakeNicknames(mapOf(1L to "판다"))
        val page = PublicReviewService(FakePort(listOf(diary(10, 1), diary(9, 2), diary(8, 1))), nicknames).list(913, null, null)

        assertEquals(listOf("판다", "맛집러", "판다"), page.items.map { it.nickname })
        assertEquals(1, nicknames.calls)
        assertNull(page.nextCursor)
    }

    @Test
    fun `mine은 로그인한 본인 일기에만 true다`() {
        val page = PublicReviewService(FakePort(listOf(diary(10, 1), diary(9, 2))), FakeNicknames(emptyMap())).list(913, viewerId = 2, cursor = null)

        assertEquals(listOf(false, true), page.items.map { it.mine })
    }

    @Test
    fun `21편이면 다음 커서가 있다`() {
        val page = PublicReviewService(FakePort((1..21).map { diary(100L - it, 1) }), FakeNicknames(emptyMap())).list(913, null, null)

        assertEquals(20, page.items.size)
        assertEquals(ReviewCursor(LocalDate.of(2026, 12, 1), 80), page.nextCursor)
    }
}
