package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.PublicReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor

/** 가게의 공개 일기 목록. [viewerId]는 로그인했으면 그 사람 (mine 표시용). */
interface PublicReviewsUseCase {
    fun list(restaurantId: Long, viewerId: Long?, cursor: ReviewCursor?): PublicReviewPage
}
