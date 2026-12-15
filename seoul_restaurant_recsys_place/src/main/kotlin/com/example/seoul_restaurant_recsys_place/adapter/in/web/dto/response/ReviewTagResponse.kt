package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.ReviewTagCount

data class ReviewTagListResponse(val items: List<ReviewTagResponse>)

data class ReviewTagResponse(val tag: String, val count: Int) {
    companion object {
        fun from(count: ReviewTagCount) = ReviewTagResponse(count.tag.name, count.count)
    }
}
