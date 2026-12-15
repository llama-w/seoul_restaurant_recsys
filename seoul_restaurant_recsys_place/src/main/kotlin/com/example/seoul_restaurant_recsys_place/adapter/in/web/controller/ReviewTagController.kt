package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.ReviewTagListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.ReviewTagResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.ReviewTagUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

/** 리뷰 선택 버튼 개수 (spec/features/place-review-tags.md). 로그인 불필요. */
@RestController
@RequestMapping("/api/v1/places")
class ReviewTagController(
    private val reviewTags: ReviewTagUseCase,
) {

    @GetMapping("/{id}/review-tags")
    fun list(@PathVariable id: String): ApiResponse<ReviewTagListResponse> =
        ApiResponse.ok(ReviewTagListResponse(reviewTags.count(parseRestaurantId(id)).map(ReviewTagResponse::from)))
}
