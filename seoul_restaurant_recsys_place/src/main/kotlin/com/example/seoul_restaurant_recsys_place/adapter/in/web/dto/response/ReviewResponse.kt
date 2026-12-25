package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.Review
import java.time.Instant

/** 일기 하나. visitedOn은 "YYYY-MM-DD", visibility는 PRIVATE|PUBLIC, tags는 버튼 코드. */
data class ReviewResponse(
    val id: Long,
    val restaurantId: Long,
    val userId: Long,
    val rating: Int,
    val content: String?,
    val tags: List<String>,
    val visitedOn: String,
    val visibility: String,
    val createdAt: Instant,
) {
    companion object {
        fun from(review: Review) = ReviewResponse(
            id = review.id,
            restaurantId = review.restaurantId,
            userId = review.userId,
            rating = review.rating,
            content = review.content,
            tags = review.tags.map { it.name },
            visitedOn = review.visitedOn.toString(),
            visibility = review.visibility.name,
            createdAt = review.createdAt,
        )
    }
}

data class DeletedReviewResponse(val id: Long, val deleted: Boolean = true)
