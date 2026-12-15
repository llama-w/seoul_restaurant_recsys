package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseBbox
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseLimit
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/api/v1/places")
class PlaceController(
    private val searchPlaces: SearchPlacesUseCase,
) {

    @GetMapping
    fun search(
        @RequestParam(required = false) bbox: String?,
        @RequestParam(required = false) category: String?,
        @RequestParam(required = false) limit: String?,
    ): ApiResponse<PlaceListResponse> {
        val query = SearchPlacesQuery(
            bbox = parseBbox(bbox),
            category = category,
            limit = limit?.let { parseLimit(it) } ?: SearchPlacesQuery.DEFAULT_LIMIT,
        )
        return ApiResponse.ok(PlaceListResponse(searchPlaces.search(query).map(PlaceResponse::from)))
    }
}
