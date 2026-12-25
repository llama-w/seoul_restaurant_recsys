package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch

interface EditReviewUseCase {
    fun update(userId: Long, reviewId: Long, patch: ReviewPatch): Review

    fun delete(userId: Long, reviewId: Long)
}
