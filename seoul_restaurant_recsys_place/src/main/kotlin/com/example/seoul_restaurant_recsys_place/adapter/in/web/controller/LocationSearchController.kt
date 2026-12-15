package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.LocationResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.LocationSearchResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchLocationsUseCase
import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

/** 주소·역·가게 검색 (spec/features/place-location-search.md). 검색어는 로그에 남기지 않는다. */
@RestController
@RequestMapping("/api/v1/places")
class LocationSearchController(
    private val searchLocations: SearchLocationsUseCase,
) {

    @GetMapping("/search")
    fun search(@RequestParam(required = false) q: String?): ApiResponse<LocationSearchResponse> {
        val results = searchLocations.search(LocationQuery.parse(q))
        return ApiResponse.ok(LocationSearchResponse(results.map(LocationResponse::from)))
    }
}
