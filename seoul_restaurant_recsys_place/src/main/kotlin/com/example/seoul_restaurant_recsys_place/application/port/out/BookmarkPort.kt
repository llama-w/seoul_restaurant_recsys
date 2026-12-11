package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

interface BookmarkPort {
    /**
     * 한 트랜잭션으로 저장한다. 같은 유저의 저장은 직렬화해서 동시 요청에도 상한을 넘지 않는다.
     * 음식점이 없거나 폐업이면 [RestaurantNotFoundException], 새 가게인데 상한이면 BookmarkLimitException.
     * 이미 저장한 가게면 그대로 둔다 (저장 시각도 바꾸지 않는다).
     */
    fun add(userId: Long, restaurantId: Long)

    /** 없어도 성공. 폐업한 가게도 지운다. */
    fun remove(userId: Long, restaurantId: Long)

    /** 영업 중인 가게만 최근 저장 순으로 [limit] 개까지. */
    fun findActive(userId: Long, limit: Int): List<PlaceSummary>
}
