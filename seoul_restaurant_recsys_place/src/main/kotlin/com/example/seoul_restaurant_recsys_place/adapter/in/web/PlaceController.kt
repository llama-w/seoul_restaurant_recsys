package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.InvalidBoundingBoxException
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
@RequestMapping("/api/v1/places")
class PlaceController(
    private val searchPlaces: SearchPlacesUseCase,
) {

    // 파라미터를 문자열로 받아 직접 파싱한다: 형식 오류도 스펙의 오류 코드로 응답하기 위해서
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

    private fun parseBbox(raw: String?): BoundingBox {
        val parts = raw?.split(",")?.map { it.trim().toDoubleOrNull() }
        if (parts == null || parts.size != 4 || parts.any { it == null }) {
            throw InvalidBoundingBoxException("bbox는 minLng,minLat,maxLng,maxLat 형식의 숫자 4개여야 합니다.")
        }
        return BoundingBox(parts[0]!!, parts[1]!!, parts[2]!!, parts[3]!!)
    }

    private fun parseLimit(raw: String): Int =
        raw.toIntOrNull() ?: throw InvalidLimitException("limit은 정수여야 합니다.")
}
