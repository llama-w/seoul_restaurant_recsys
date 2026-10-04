package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

class SearchPlacesService(
    private val placeQueryPort: PlaceQueryPort,
) : SearchPlacesUseCase {

    override fun search(query: SearchPlacesQuery): List<PlaceSummary> {
        query.category?.let {
            if (!placeQueryPort.categoryExists(it)) throw UnknownCategoryException(it)
        }
        return placeQueryPort.findActiveInBbox(query.bbox, query.category, query.limit)
    }
}
