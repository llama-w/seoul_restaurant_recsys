package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail

/** 가게 상세와 메뉴 (spec/features/place-menus.md). */
interface GetPlaceUseCase {
    fun get(restaurantId: Long): PlaceDetail
}
