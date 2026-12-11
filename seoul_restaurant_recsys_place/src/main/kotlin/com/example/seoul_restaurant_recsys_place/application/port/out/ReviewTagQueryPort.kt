package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.ReviewTag

interface ReviewTagQueryPort {
    /** 가게 리뷰의 버튼별 개수. 0명인 버튼은 없을 수 있다. 음식점이 없거나 폐업이면 [RestaurantNotFoundException]. */
    fun countTags(restaurantId: Long): Map<ReviewTag, Int>
}
