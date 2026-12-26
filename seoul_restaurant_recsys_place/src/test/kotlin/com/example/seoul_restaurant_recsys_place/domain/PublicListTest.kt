package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/** 공개 리스트 규칙 (spec/features/place-public-lists.md). */
class PublicListTest {

    private val createdAt = Instant.parse("2026-12-20T01:02:03.123456Z")

    @Test
    fun `sort 는 없으면 popular 이고 그 밖의 값은 거부한다`() {
        assertEquals(PublicListSort.POPULAR, PublicListSort.of(null))
        assertEquals(PublicListSort.POPULAR, PublicListSort.of("popular"))
        assertEquals(PublicListSort.RECENT, PublicListSort.of("recent"))
        listOf("", "POPULAR", "new").forEach { assertFailsWith<InvalidSortException> { PublicListSort.of(it) } }
    }

    @Test
    fun `커서는 만든 값을 마이크로초까지 그대로 되돌린다`() {
        val cursor = PublicListCursor(likeCount = 3, createdAt = createdAt, folderId = 42)

        PublicListSort.entries.forEach { sort ->
            val restored = PublicListCursor.decode(cursor.encode(sort), sort)!!
            assertEquals(createdAt, restored.createdAt)
            assertEquals(42, restored.folderId)
        }
        assertEquals(3, PublicListCursor.decode(cursor.encode(PublicListSort.POPULAR), PublicListSort.POPULAR)!!.likeCount)
        assertNull(PublicListCursor.decode(null, PublicListSort.RECENT))
    }

    @Test
    fun `깨진 커서나 다른 sort 의 커서는 거부한다`() {
        val popular = PublicListCursor(1, createdAt, 2).encode(PublicListSort.POPULAR)

        assertFailsWith<InvalidCursorException> { PublicListCursor.decode(popular, PublicListSort.RECENT) }
        listOf("", "!!!", "abc", "cG9wdWxhcjp4Onk6eg").forEach {
            assertFailsWith<InvalidCursorException> { PublicListCursor.decode(it, PublicListSort.POPULAR) }
        }
    }

    @Test
    fun `내 리스트에는 좋아요를 누를 수 없다`() {
        assertFailsWith<OwnListLikeException> { PublicLists.checkCanLike(ownerId = 7, userId = 7) }
        PublicLists.checkCanLike(ownerId = 7, userId = 8)
    }

    @Test
    fun `신고 사유는 앞뒤 공백을 지운 200자까지이고 비면 없다`() {
        assertNull(PublicLists.reportReason(null))
        assertNull(PublicLists.reportReason("  "))
        assertEquals("광고", PublicLists.reportReason(" 광고 "))
        assertEquals("가".repeat(200), PublicLists.reportReason("가".repeat(200)))
        val long = assertFailsWith<InvalidReportException> { PublicLists.reportReason("가".repeat(201)) }
        assertEquals("reason은 200자까지입니다.", long.message)
        val nul = assertFailsWith<InvalidReportException> { PublicLists.reportReason("광\u0000고") }
        assertEquals("reason에 쓸 수 없는 문자가 있습니다.", nul.message)
    }

    @Test
    fun `닉네임이 없으면 맛집러`() {
        assertEquals("맛집러", PublicLists.nickname(null))
        assertEquals("졸린 판다 3", PublicLists.nickname("졸린 판다 3"))
    }

    @Test
    fun `인기 칭호는 좋아요 합계 50개부터와 이번 주 순위로 붙는다`() {
        assertEquals(emptyList(), PopularTitle.of(totalLikes = 49, weeklyTop = false))
        assertEquals(listOf(PopularTitle.EVERYONES_GOURMET), PopularTitle.of(50, weeklyTop = false))
        assertEquals(listOf(PopularTitle.WEEKLY_TOP), PopularTitle.of(3, weeklyTop = true))
        assertEquals(PopularTitle.entries.toList(), PopularTitle.of(50, weeklyTop = true))
    }
}
