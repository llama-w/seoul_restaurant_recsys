package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.ReviewTagCount

/** 리뷰 선택 버튼 집계 (spec/features/place-review-tags.md). */
interface ReviewTagUseCase {
    /** 많은 순, 0명은 뺀다. */
    fun count(restaurantId: Long): List<ReviewTagCount>
}
