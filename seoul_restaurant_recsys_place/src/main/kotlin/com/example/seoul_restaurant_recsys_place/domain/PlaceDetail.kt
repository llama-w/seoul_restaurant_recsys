package com.example.seoul_restaurant_recsys_place.domain

/** 가게 메뉴 하나. [price]는 자료에 없거나 이상한 값이면 null. */
data class Menu(val name: String, val price: Int?)

/** 메뉴 자료의 출처. [code]는 restaurant_menu.source 값, [label]과 [asOf]는 화면에 적는 이름과 기준 연도다. */
enum class MenuSource(val code: String, val label: String, val asOf: String) {
    SEOUL_TOURISM_2022("seoul_tourism_2022", "서울관광재단", "2022"),
}

/** 가게 상세 (spec/features/place-menus.md). 메뉴가 없으면 [menuSource]는 null. */
data class PlaceDetail(val place: PlaceSummary, val menus: List<Menu>, val menuSource: MenuSource?)
