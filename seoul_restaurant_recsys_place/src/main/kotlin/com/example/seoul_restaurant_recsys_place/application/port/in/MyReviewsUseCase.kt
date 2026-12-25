package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.MyReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor

/** 내 일기 목록 (spec/features/place-visit-diary.md). */
interface MyReviewsUseCase {
    /** 간 날짜 최근순 20편씩. */
    fun list(userId: Long, cursor: ReviewCursor?): MyReviewPage
}
