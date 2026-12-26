package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace

interface MyReviewPort {
    /**
     * 내 일기를 visited_on DESC, id DESC 순으로 [cursor] 다음부터 최대 [limit]편. 폐업한 가게의 일기도 준다.
     * [restaurantId]가 있으면 그 가게의 일기만.
     */
    fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int): List<MyReviewItem>

    /** 다녀온 가게를 최근 일기의 visited_on DESC, id DESC 순으로 최대 [limit]곳. 폐업한 가게도 준다. */
    fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace>

    /** 일기를 쓴 가게 수 (먹 등급 기준). */
    fun countPlaces(userId: Long): Int
}
