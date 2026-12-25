package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.PublicReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor

interface PublicReviewPort {
    /** 그 가게의 PUBLIC 일기를 visited_on DESC, id DESC 순으로 [cursor] 다음부터 최대 [limit]편. 가게가 없거나 폐업이면 [RestaurantNotFoundException]. */
    fun findPublic(restaurantId: Long, cursor: ReviewCursor?, limit: Int): List<PublicReview>
}
