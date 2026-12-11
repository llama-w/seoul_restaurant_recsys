package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.ReviewTagUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewTagQueryPort
import com.example.seoul_restaurant_recsys_place.domain.ReviewTagCount
import com.example.seoul_restaurant_recsys_place.domain.ReviewTags

class ReviewTagService(
    private val reviewTagQueryPort: ReviewTagQueryPort,
) : ReviewTagUseCase {

    override fun count(restaurantId: Long): List<ReviewTagCount> = ReviewTags.rank(reviewTagQueryPort.countTags(restaurantId))
}
