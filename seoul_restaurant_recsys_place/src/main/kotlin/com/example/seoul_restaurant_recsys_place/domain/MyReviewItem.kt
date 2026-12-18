package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant

/** 내가 쓴 리뷰 한 건과 그 가게 (spec/features/place-my-reviews.md). [tags]는 고른 선택 버튼, 없으면 빈 목록. */
data class MyReviewItem(
    val reviewId: Long,
    val rating: Int,
    val tags: List<ReviewTag>,
    val createdAt: Instant,
    val place: PlaceSummary,
) {
    companion object {
        const val MAX_LIST = 100
    }
}
