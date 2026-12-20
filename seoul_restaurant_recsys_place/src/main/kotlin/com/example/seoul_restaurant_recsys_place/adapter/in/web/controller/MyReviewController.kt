package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.MyReviewListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.MyReviewResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

/** 내 리뷰 목록 (spec/features/place-my-reviews.md). */
@RestController
@RequestMapping("/api/v1/places")
class MyReviewController(
    private val myReviews: MyReviewsUseCase,
) {

    @GetMapping("/reviews/mine")
    fun mine(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<MyReviewListResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        return ApiResponse.ok(MyReviewListResponse(myReviews.list(user).map(MyReviewResponse::from)))
    }
}
