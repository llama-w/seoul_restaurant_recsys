package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceDetailResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetPlaceUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

/** 가게 상세와 메뉴 (contracts/openapi/place-detail.yml). 로그인 불필요. */
@RestController
@RequestMapping("/api/v1/places")
class PlaceDetailController(
    private val getPlace: GetPlaceUseCase,
) {

    @GetMapping("/{id}")
    fun get(@PathVariable id: String): ApiResponse<PlaceDetailResponse> =
        ApiResponse.ok(PlaceDetailResponse.from(getPlace.get(parseRestaurantId(id))))
}
