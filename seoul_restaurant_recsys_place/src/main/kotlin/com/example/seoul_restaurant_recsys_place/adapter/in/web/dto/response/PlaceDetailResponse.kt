package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail

data class PlaceDetailResponse(val place: PlaceResponse, val menus: MenusResponse) {
    companion object {
        fun from(detail: PlaceDetail) = PlaceDetailResponse(
            place = PlaceResponse.from(detail.place),
            menus = MenusResponse(
                items = detail.menus.map { MenuResponse(it.name, it.price) },
                source = detail.menuSource?.label,
                asOf = detail.menuSource?.asOf,
            ),
        )
    }
}

data class MenusResponse(val items: List<MenuResponse>, val source: String?, val asOf: String?)

data class MenuResponse(val name: String, val price: Int?)
