package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.MyReviewListResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import org.springframework.web.bind.annotation.RestController

/** 내 일기 목록 (spec/features/place-visit-diary.md). */
@RestController
@RequestMapping("/api/v1/places")
class MyReviewController(
    private val myReviews: MyReviewsUseCase,
) {

    @GetMapping("/reviews/mine")
    fun mine(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestParam(required = false) cursor: String?,
    ): ApiResponse<MyReviewListResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        return ApiResponse.ok(MyReviewListResponse.from(myReviews.list(user, ReviewCursor.decode(cursor))))
    }
}
