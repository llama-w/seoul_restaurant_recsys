package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals

/** 앱 Core 의 TasteLevel, TasteTitle 과 같은 규칙 (spec/features/front-meok-levels-hero.md). */
class TasteProfileTest {

    private fun review(vararg tags: ReviewTag, category: String = "ETC") = MyReviewItem(
        reviewId = 1,
        rating = 4,
        tags = tags.toList(),
        createdAt = Instant.EPOCH,
        content = null,
        visitedOn = java.time.LocalDate.of(2026, 12, 1),
        visibility = Visibility.PRIVATE,
        place = PlaceSummary(1, "가게", category, 37.5, 127.0, 0, null),
    )

    /** 업종 칭호가 끼지 않게 업종을 돌려 가며 만든다. */
    private fun reviews(tags: List<List<ReviewTag>>): List<MyReviewItem> {
        val categories = listOf("KOREAN", "CHINESE", "JAPANESE", "WESTERN", "SNACK", "CHICKEN")
        return tags.mapIndexed { i, t -> review(*t.toTypedArray(), category = categories[i % categories.size]) }
    }

    private fun tagged(tag: ReviewTag, count: Int, total: Int) =
        reviews((0 until total).map { if (it < count) listOf(tag) else emptyList() })

    @Test
    fun `먹 등급은 리뷰 수 0, 1, 3, 10, 30 에서 오른다`() {
        val expected = mapOf(0 to 1, 1 to 2, 2 to 2, 3 to 3, 9 to 3, 10 to 4, 29 to 4, 30 to 5, 100 to 5)

        expected.forEach { (count, level) -> assertEquals(level, TasteLevel.of(count), "count=$count") }
    }

    @Test
    fun `리뷰가 5개 미만이면 칭호가 없다`() {
        assertEquals(emptyList(), TasteTitles.of(List(4) { review(ReviewTag.SOLO, category = "CAFE") }))
    }

    @Test
    fun `절반 이상이면 칭호가 붙는다`() {
        assertEquals(listOf("SOLO"), TasteTitles.of(tagged(ReviewTag.SOLO, 3, 5)))
        assertEquals(listOf("SOLO"), TasteTitles.of(tagged(ReviewTag.SOLO, 3, 6)))
        assertEquals(emptyList(), TasteTitles.of(tagged(ReviewTag.SOLO, 2, 6)))
        listOf(ReviewTag.GROUP, ReviewTag.VALUE, ReviewTag.WAITING).forEach {
            assertEquals(listOf(it.name), TasteTitles.of(tagged(it, 5, 5)))
        }
        assertEquals(emptyList(), TasteTitles.of(tagged(ReviewTag.CLEAN, 5, 5)))
    }

    @Test
    fun `비율 높은 것 먼저, 같으면 표 순서, 2개까지`() {
        val higher = reviews(
            List(3) { listOf(ReviewTag.VALUE, ReviewTag.SOLO) } + listOf(listOf(ReviewTag.VALUE), emptyList(), emptyList()),
        )
        assertEquals(listOf("VALUE", "SOLO"), TasteTitles.of(higher))

        val same = reviews(List(5) { listOf(ReviewTag.WAITING, ReviewTag.VALUE, ReviewTag.GROUP) })
        assertEquals(listOf("GROUP", "VALUE"), TasteTitles.of(same))
    }

    @Test
    fun `업종 칭호는 비율이 높아도 마지막이고 동률이면 지도 업종 순서`() {
        val list = (0 until 6).map {
            if (it < 3) review(ReviewTag.SOLO, category = "CAFE") else review(category = "CAFE")
        }
        assertEquals(listOf("SOLO", "CAFE"), TasteTitles.of(list))

        val tie = (0 until 6).map { review(category = if (it < 3) "CAFE" else "JAPANESE") }
        assertEquals(listOf("JAPANESE"), TasteTitles.of(tie))
    }
}
