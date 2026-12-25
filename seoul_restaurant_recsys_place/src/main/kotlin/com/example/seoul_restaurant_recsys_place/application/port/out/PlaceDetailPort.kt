package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail

interface PlaceDetailPort {
    /** 가게와 메뉴(자료 순서대로 최대 [menuLimit]개). 음식점이 없거나 폐업이면 [RestaurantNotFoundException]. */
    fun find(restaurantId: Long, menuLimit: Int): PlaceDetail
}
