package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import java.time.Instant

data class MyReviewListResponse(val items: List<MyReviewResponse>)

data class MyReviewResponse(
    val reviewId: Long,
    val rating: Int,
    val tags: List<String>,
    val createdAt: Instant,
    val place: PlaceResponse,
) {
    companion object {
        fun from(review: MyReviewItem) = MyReviewResponse(
            reviewId = review.reviewId,
            rating = review.rating,
            tags = review.tags.map { it.name },
            createdAt = review.createdAt,
            place = PlaceResponse.from(review.place),
        )
    }
}
