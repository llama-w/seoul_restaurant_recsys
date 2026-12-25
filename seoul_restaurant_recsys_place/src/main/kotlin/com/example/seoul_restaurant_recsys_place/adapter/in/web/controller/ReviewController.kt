package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseNewReview
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.ReviewResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import java.time.LocalDate
import tools.jackson.databind.json.JsonMapper

@RestController
@RequestMapping("/api/v1/places")
class ReviewController(
    private val createReview: CreateReviewUseCase,
    private val jsonMapper: JsonMapper,
) {

    // 검증 순서: X-User-Id → 경로 id → 본문 (첫 오류로 응답). 본문은 문자열로 받아 직접 파싱한다 ("5" 같은 형 변환을 막기 위해)
    @PostMapping("/{id}/reviews")
    fun create(
        @PathVariable id: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ResponseEntity<ApiResponse<ReviewResponse>> {
        val command = CreateReviewCommand(
            userId = parseUserId(userId ?: throw MissingUserIdException()),
            restaurantId = parseRestaurantId(id),
            review = parseNewReview(jsonMapper, body, LocalDate.now(VisitDates.ZONE)),
        )
        val review = createReview.create(command)
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse(HttpStatus.CREATED.value(), ReviewResponse.from(review)))
    }
}
