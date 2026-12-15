package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.RequestIdFilter
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseBbox
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseLimit
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceRecommendResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import jakarta.servlet.http.HttpServletRequest
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/api/v1/places")
class PlaceRecommendController(
    private val recommendPlaces: RecommendPlacesUseCase,
) {

    // 검증 순서: bbox → limit → X-User-Id → category 존재 여부(서비스, 첫 오류로 응답)
    @GetMapping("/recommend")
    fun recommend(
        @RequestParam(required = false) bbox: String?,
        @RequestParam(required = false) limit: String?,
        @RequestParam(required = false) category: String?,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        request: HttpServletRequest,
    ): ApiResponse<PlaceRecommendResponse> {
        val query = RecommendPlacesQuery(
            bbox = parseBbox(bbox),
            limit = limit?.let { parseLimit(it) } ?: SearchPlacesQuery.DEFAULT_LIMIT,
            userId = userId?.let { parseUserId(it) },
            category = category,
        )
        val response = PlaceRecommendResponse.from(recommendPlaces.recommend(query))
        // 요청 완료 로그의 strategy (RequestIdFilter 가 읽는다)
        request.setAttribute(RequestIdFilter.STRATEGY_ATTRIBUTE, response.strategy)
        return ApiResponse.ok(response)
    }
}
