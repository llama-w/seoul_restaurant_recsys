package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.EditReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch

class EditReviewService(
    private val reviewWritePort: ReviewWritePort,
    private val followUp: ReviewWriteFollowUp,
) : EditReviewUseCase {

    override fun update(userId: Long, reviewId: Long, patch: ReviewPatch): Review {
        val write = reviewWritePort.update(userId, reviewId, patch)
        followUp.after(write)
        return write.review
    }

    override fun delete(userId: Long, reviewId: Long) {
        followUp.after(reviewWritePort.delete(userId, reviewId))
    }
}
