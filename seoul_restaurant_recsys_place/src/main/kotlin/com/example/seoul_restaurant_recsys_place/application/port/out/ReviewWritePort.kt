package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import com.example.seoul_restaurant_recsys_place.domain.ReviewWrite

class RestaurantNotFoundException(restaurantId: Long) : RuntimeException("음식점을 찾을 수 없습니다: $restaurantId")

/** 없는 일기와 남의 일기를 같은 예외로 알린다 (남의 일기가 있는지 드러내지 않기 위해서). */
class ReviewNotFoundException(reviewId: Long) : RuntimeException("일기를 찾을 수 없습니다: $reviewId")

/**
 * 일기 쓰기, 고치기, 지우기. 메서드마다 한 트랜잭션으로 일기, 선택 버튼, restaurant_stat 재집계를 끝내고
 * 그 사람·가게의 반영 별점 전후를 ReviewWrite로 돌려준다. 탈퇴한 사람이면 [DeletedUserException].
 */
interface ReviewWritePort {
    /** 음식점이 없거나 폐업이면 [RestaurantNotFoundException]. 같은 가게에 여러 편을 쓸 수 있다. */
    fun create(userId: Long, restaurantId: Long, review: NewReview): ReviewWrite

    /** 내 일기가 아니거나 없으면 [ReviewNotFoundException]. 폐업한 가게의 일기도 고칠 수 있다. */
    fun update(userId: Long, reviewId: Long, patch: ReviewPatch): ReviewWrite

    /** 내 일기가 아니거나 없으면 [ReviewNotFoundException]. */
    fun delete(userId: Long, reviewId: Long): ReviewWrite
}
