package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.Review

class MissingUserIdException : RuntimeException("로그인이 필요합니다.")

class InvalidRestaurantIdException(message: String) : RuntimeException(message)

data class CreateReviewCommand(
    val userId: Long,
    val restaurantId: Long,
    val review: NewReview,
)

interface CreateReviewUseCase {
    fun create(command: CreateReviewCommand): Review
}
