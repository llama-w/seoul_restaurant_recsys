package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetPlaceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceDetailPort
import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail

class GetPlaceService(
    private val placeDetailPort: PlaceDetailPort,
) : GetPlaceUseCase {

    override fun get(restaurantId: Long): PlaceDetail = placeDetailPort.find(restaurantId, MENU_LIMIT)

    private companion object {
        const val MENU_LIMIT = 100
    }
}
