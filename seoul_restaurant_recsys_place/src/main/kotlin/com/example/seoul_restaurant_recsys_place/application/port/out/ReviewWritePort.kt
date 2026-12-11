package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag

class RestaurantNotFoundException(restaurantId: Long) : RuntimeException("음식점을 찾을 수 없습니다: $restaurantId")

class DuplicateReviewException(userId: Long, restaurantId: Long) :
    RuntimeException("이미 리뷰를 남긴 음식점입니다: user=$userId restaurant=$restaurantId")

interface ReviewWritePort {
    /**
     * 한 트랜잭션으로 리뷰와 선택 버튼([tags])을 저장하고 restaurant_stat을 재집계한다. 반환값에 음식점 좌표(lng, lat)를 싣는다.
     * 음식점이 없거나 폐업이면 [RestaurantNotFoundException], 같은 유저의 리뷰가 이미 있으면 [DuplicateReviewException].
     */
    fun create(userId: Long, restaurantId: Long, rating: Int, content: String?, tags: Set<ReviewTag> = emptySet()): Review
}
