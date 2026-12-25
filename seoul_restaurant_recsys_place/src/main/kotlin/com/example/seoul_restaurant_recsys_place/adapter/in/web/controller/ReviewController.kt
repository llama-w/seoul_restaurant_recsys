package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseNewReview
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseReviewId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseReviewPatch
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.DeletedReviewResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicReviewListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.ReviewResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.EditReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicReviewsUseCase
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PatchMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import tools.jackson.databind.json.JsonMapper
import java.time.Clock

@RestController
@RequestMapping("/api/v1/places")
class ReviewController(
    private val createReview: CreateReviewUseCase,
    private val editReview: EditReviewUseCase,
    private val publicReviews: PublicReviewsUseCase,
    private val jsonMapper: JsonMapper,
    private val clock: Clock,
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
            review = parseNewReview(jsonMapper, body, VisitDates.today(clock)),
        )
        val review = createReview.create(command)
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse(HttpStatus.CREATED.value(), ReviewResponse.from(review)))
    }

    // 로그인 선택. 헤더가 있으면 형식을 검사하고 mine 표시에 쓴다. 검증 순서: X-User-Id → 경로 id → cursor
    @GetMapping("/{id}/reviews")
    fun listPublic(
        @PathVariable id: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestParam(required = false) cursor: String?,
    ): ApiResponse<PublicReviewListResponse> {
        val viewer = userId?.let { parseUserId(it) }
        val restaurantId = parseRestaurantId(id)
        return ApiResponse.ok(PublicReviewListResponse.from(publicReviews.list(restaurantId, viewer, ReviewCursor.decode(cursor))))
    }

    @PatchMapping("/reviews/{reviewId}")
    fun update(
        @PathVariable reviewId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ApiResponse<ReviewResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        val id = parseReviewId(reviewId)
        val review = editReview.update(user, id, parseReviewPatch(jsonMapper, body, VisitDates.today(clock)))
        return ApiResponse(HttpStatus.OK.value(), ReviewResponse.from(review))
    }

    @DeleteMapping("/reviews/{reviewId}")
    fun delete(
        @PathVariable reviewId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<DeletedReviewResponse> {
        val user = parseUserId(userId ?: throw MissingUserIdException())
        val id = parseReviewId(reviewId)
        editReview.delete(user, id)
        return ApiResponse(HttpStatus.OK.value(), DeletedReviewResponse(id))
    }
}
