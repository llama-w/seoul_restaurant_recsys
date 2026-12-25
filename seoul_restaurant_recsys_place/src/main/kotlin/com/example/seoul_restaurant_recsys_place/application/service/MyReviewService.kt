package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.pageOf

class MyReviewService(
    private val myReviewPort: MyReviewPort,
) : MyReviewsUseCase {
    override fun list(userId: Long, cursor: ReviewCursor?): MyReviewPage {
        val (items, next) = pageOf(myReviewPort.findMine(userId, cursor, ReviewCursor.PAGE_SIZE + 1)) { ReviewCursor(it.visitedOn, it.reviewId) }
        return MyReviewPage(items, next)
    }
}
