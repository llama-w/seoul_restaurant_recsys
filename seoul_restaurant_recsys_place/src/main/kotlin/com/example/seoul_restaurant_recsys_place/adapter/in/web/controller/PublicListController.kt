package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseFolderId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseProfileUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseReportReason
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.ProfileResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicListCardResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicListDetailResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicListLikeResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicListPageResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PublicListReportResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListUseCase
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import tools.jackson.databind.json.JsonMapper

/**
 * 공개 맛집 리스트 (contracts/openapi/place-public-lists.yml). 조회는 로그인이 선택, 좋아요·신고는 필수.
 * 검증 순서: X-User-Id → 경로 id·쿼리 → 본문 (첫 오류로 응답).
 */
@RestController
@RequestMapping("/api/v1/places")
class PublicListController(
    private val publicLists: PublicListUseCase,
    private val jsonMapper: JsonMapper,
) {

    @GetMapping("/public-lists")
    fun page(
        @RequestParam(required = false) sort: String?,
        @RequestParam(required = false) cursor: String?,
    ): ApiResponse<PublicListPageResponse> {
        val order = PublicListSort.of(sort)
        val page = publicLists.page(order, PublicListCursor.decode(cursor, order))
        return ApiResponse.ok(
            PublicListPageResponse(page.items.map(PublicListCardResponse::from), page.next?.encode(order))
        )
    }

    @GetMapping("/public-lists/{folderId}")
    fun detail(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PublicListDetailResponse> {
        val viewer = userId?.let(::parseUserId)
        return ApiResponse.ok(PublicListDetailResponse.from(publicLists.detail(parseFolderId(folderId), viewer)))
    }

    @PutMapping("/public-lists/{folderId}/like")
    fun like(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PublicListLikeResponse> {
        val user = requireUserId(userId)
        val id = parseFolderId(folderId)
        return ApiResponse.ok(PublicListLikeResponse(id, liked = true, likeCount = publicLists.like(user, id)))
    }

    @DeleteMapping("/public-lists/{folderId}/like")
    fun unlike(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PublicListLikeResponse> {
        val user = requireUserId(userId)
        val id = parseFolderId(folderId)
        return ApiResponse.ok(PublicListLikeResponse(id, liked = false, likeCount = publicLists.unlike(user, id)))
    }

    @PostMapping("/public-lists/{folderId}/report")
    fun report(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ApiResponse<PublicListReportResponse> {
        val user = requireUserId(userId)
        val id = parseFolderId(folderId)
        publicLists.report(user, id, parseReportReason(jsonMapper, body))
        return ApiResponse.ok(PublicListReportResponse(id, reported = true))
    }

    @GetMapping("/profiles/{userId}")
    fun profile(@PathVariable userId: String): ApiResponse<ProfileResponse> =
        ApiResponse.ok(ProfileResponse.from(publicLists.profile(parseProfileUserId(userId))))

    private fun requireUserId(raw: String?): Long = parseUserId(raw ?: throw MissingUserIdException())
}
