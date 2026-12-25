package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.MyReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace

/** 내 일기 목록과 다녀온 가게 (spec/features/place-visit-diary.md, front-visit-diary.md). */
interface MyReviewsUseCase {
    /** 간 날짜 최근순 20편씩. [restaurantId]가 있으면 그 가게의 일기만. */
    fun list(userId: Long, restaurantId: Long?, cursor: ReviewCursor?): MyReviewPage

    /** 다녀온 가게 전부 (최대 [VisitedPlace.MAX]곳), 최근 방문순. */
    fun visitedPlaces(userId: Long): List<VisitedPlace>
}
