package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.Review
import java.time.Instant

data class ReviewResponse(
    val id: Long,
    val restaurantId: Long,
    val userId: Long,
    val rating: Int,
    val content: String?,
    val createdAt: Instant,
) {
    companion object {
        fun from(review: Review) = ReviewResponse(
            id = review.id,
            restaurantId = review.restaurantId,
            userId = review.userId,
            rating = review.rating,
            content = review.content,
            createdAt = review.createdAt,
        )
    }
}
