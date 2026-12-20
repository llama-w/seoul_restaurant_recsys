package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem

interface MyReviewPort {
    /** 사용자가 쓴 리뷰를 최근 순으로 [limit]개까지. 영업 중인 가게만 싣는다. */
    fun findMine(userId: Long, limit: Int): List<MyReviewItem>
}
