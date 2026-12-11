package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import com.example.seoul_restaurant_recsys_place.domain.LocationResult

interface SearchLocationsUseCase {
    fun search(query: LocationQuery): List<LocationResult>
}
