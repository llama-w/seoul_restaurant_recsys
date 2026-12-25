package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace
import com.example.seoul_restaurant_recsys_place.domain.pageOf

class MyReviewService(
    private val myReviewPort: MyReviewPort,
) : MyReviewsUseCase {
    override fun list(userId: Long, restaurantId: Long?, cursor: ReviewCursor?): MyReviewPage {
        val found = myReviewPort.findMine(userId, restaurantId, cursor, ReviewCursor.PAGE_SIZE + 1)
        val (items, next) = pageOf(found) { ReviewCursor(it.visitedOn, it.reviewId) }
        return MyReviewPage(items, next)
    }

    override fun visitedPlaces(userId: Long): List<VisitedPlace> = myReviewPort.findVisitedPlaces(userId, VisitedPlace.MAX)
}
