package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

/** 즐겨찾기 (spec/features/place-bookmarks.md). */
interface BookmarkUseCase {
    fun add(userId: Long, restaurantId: Long)

    fun remove(userId: Long, restaurantId: Long)

    /** 최근 저장 순, 최대 500곳. 문 닫은 가게는 뺀다. */
    fun list(userId: Long): List<PlaceSummary>
}
