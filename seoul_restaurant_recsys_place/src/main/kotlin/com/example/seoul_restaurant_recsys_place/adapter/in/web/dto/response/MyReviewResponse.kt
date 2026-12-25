package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.MyReviewPage
import java.time.Instant

data class MyReviewListResponse(val items: List<MyReviewResponse>, val nextCursor: String?) {
    companion object {
        fun from(page: MyReviewPage) = MyReviewListResponse(page.items.map(MyReviewResponse::from), page.nextCursor?.encode())
    }
}

/** 내 일기 한 편. place는 가게 요약 (지금과 같은 모양). */
data class MyReviewResponse(
    val id: Long,
    val rating: Int,
    val content: String?,
    val tags: List<String>,
    val visitedOn: String,
    val visibility: String,
    val createdAt: Instant,
    val place: PlaceResponse,
) {
    companion object {
        fun from(review: MyReviewItem) = MyReviewResponse(
            id = review.reviewId,
            rating = review.rating,
            content = review.content,
            tags = review.tags.map { it.name },
            visitedOn = review.visitedOn.toString(),
            visibility = review.visibility.name,
            createdAt = review.createdAt,
            place = PlaceResponse.from(review.place),
        )
    }
}
