package com.example.seoul_restaurant_recsys_place.domain

import java.time.LocalDate

/** 가게의 공개 일기 한 편. 작성자 닉네임은 서비스가 붙인다. */
data class PublicReview(
    val id: Long,
    val userId: Long,
    val rating: Int,
    val content: String?,
    val tags: List<ReviewTag>,
    val visitedOn: LocalDate,
)

data class PublicReviewItem(val review: PublicReview, val nickname: String, val mine: Boolean)

data class PublicReviewPage(val items: List<PublicReviewItem>, val nextCursor: ReviewCursor?)

/** limit+1개를 읽은 목록에서 한 쪽과 다음 커서를 만든다 (다음 쪽이 있는지 한 번에 안다). */
internal fun <T> pageOf(fetched: List<T>, cursorOf: (T) -> ReviewCursor): Pair<List<T>, ReviewCursor?> {
    val items = fetched.take(ReviewCursor.PAGE_SIZE)
    val next = if (fetched.size > ReviewCursor.PAGE_SIZE) cursorOf(items.last()) else null
    return items to next
}
