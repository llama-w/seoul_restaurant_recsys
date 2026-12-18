package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem

/** 내 리뷰 목록 (spec/features/place-my-reviews.md). */
interface MyReviewsUseCase {
    /** 최근 쓴 순, 최대 100개. */
    fun list(userId: Long): List<MyReviewItem>
}
