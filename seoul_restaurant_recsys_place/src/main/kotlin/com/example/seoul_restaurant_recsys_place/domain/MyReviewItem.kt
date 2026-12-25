package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import java.time.LocalDate

/** 내 일기 한 편과 그 가게 (spec/features/place-visit-diary.md). [tags]는 고른 선택 버튼, 없으면 빈 목록. */
data class MyReviewItem(
    val reviewId: Long,
    val rating: Int,
    val tags: List<ReviewTag>,
    val createdAt: Instant,
    val place: PlaceSummary,
    val content: String?,
    val visitedOn: LocalDate,
    val visibility: Visibility,
) {
    companion object {
        /** 공개 프로필의 칭호 계산에 쓰는 최근 일기 수. */
        const val MAX_LIST = 100
    }
}

/** 내 일기 한 쪽. 다음 쪽이 없으면 nextCursor가 null. */
data class MyReviewPage(val items: List<MyReviewItem>, val nextCursor: ReviewCursor?)
