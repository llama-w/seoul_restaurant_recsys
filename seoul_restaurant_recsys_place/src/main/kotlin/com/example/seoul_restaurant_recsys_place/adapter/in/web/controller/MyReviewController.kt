package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.MyReviewListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.VisitedPlaceListResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import org.springframework.web.bind.annotation.RestController

/** 내 일기 목록과 다녀온 가게 (spec/features/place-visit-diary.md, front-visit-diary.md). */
@RestController
@RequestMapping("/api/v1/places")
class MyReviewController(
    private val myReviews: MyReviewsUseCase,
) {

    // 검증 순서: X-User-Id → placeId → cursor
    @GetMapping("/reviews/mine")
    fun mine(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestParam(required = false) placeId: String?,
        @RequestParam(required = false) cursor: String?,
    ): ApiResponse<MyReviewListResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        val restaurantId = placeId?.let { parseRestaurantId(it) }
        return ApiResponse.ok(MyReviewListResponse.from(myReviews.list(user, restaurantId, ReviewCursor.decode(cursor))))
    }

    @GetMapping("/reviews/mine/places")
    fun visitedPlaces(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<VisitedPlaceListResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        return ApiResponse.ok(VisitedPlaceListResponse.from(myReviews.visitedPlaces(user)))
    }
}
