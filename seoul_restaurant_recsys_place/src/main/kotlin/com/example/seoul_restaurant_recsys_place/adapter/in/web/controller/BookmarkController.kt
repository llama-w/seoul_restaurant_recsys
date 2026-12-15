package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

/** 즐겨찾기 (spec/features/place-bookmarks.md). 검증 순서: X-User-Id → 경로 id (첫 오류로 응답). */
@RestController
@RequestMapping("/api/v1/places")
class BookmarkController(
    private val bookmarks: BookmarkUseCase,
) {

    @PutMapping("/{id}/bookmark")
    fun add(
        @PathVariable id: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkResponse> {
        val user = requireUserId(userId)
        val restaurantId = parseRestaurantId(id)
        bookmarks.add(user, restaurantId)
        return ApiResponse.ok(BookmarkResponse(restaurantId, bookmarked = true))
    }

    @DeleteMapping("/{id}/bookmark")
    fun remove(
        @PathVariable id: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkResponse> {
        val user = requireUserId(userId)
        val restaurantId = parseRestaurantId(id)
        bookmarks.remove(user, restaurantId)
        return ApiResponse.ok(BookmarkResponse(restaurantId, bookmarked = false))
    }

    @GetMapping("/bookmarks")
    fun list(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PlaceListResponse> =
        ApiResponse.ok(PlaceListResponse(bookmarks.list(requireUserId(userId)).map(PlaceResponse::from)))

    private fun requireUserId(raw: String?): Long = parseUserId(raw ?: throw MissingUserIdException())
}
