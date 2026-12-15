package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parsePreferenceRequest
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.FoodTypesResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PreferenceResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.FoodPreferenceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.domain.FoodCatalog
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import tools.jackson.databind.json.JsonMapper

/** 음식 목록과 내 음식 취향 (spec/features/user-onboarding.md). */
@RestController
@RequestMapping("/api/v1/places")
class FoodPreferenceController(
    private val foodPreferences: FoodPreferenceUseCase,
    private val jsonMapper: JsonMapper,
) {

    /** 로그인 불필요. 목록의 정본은 place 다. */
    @GetMapping("/food-types")
    fun foodTypes(): ApiResponse<FoodTypesResponse> = ApiResponse.ok(FoodTypesResponse.from(FoodCatalog))

    @GetMapping("/preferences")
    fun get(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PreferenceResponse> =
        ApiResponse.ok(PreferenceResponse.from(foodPreferences.get(requireUserId(userId))))

    // 검증 순서: X-User-Id → 본문 (첫 오류로 응답). 본문은 문자열로 받아 직접 파싱한다
    @PutMapping("/preferences")
    fun replace(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ApiResponse<PreferenceResponse> {
        val id = requireUserId(userId)
        val request = parsePreferenceRequest(jsonMapper, body)
        return ApiResponse.ok(PreferenceResponse.from(foodPreferences.replace(id, request.likes, request.dislikes)))
    }

    private fun requireUserId(raw: String?): Long = parseUserId(raw ?: throw MissingUserIdException())
}
