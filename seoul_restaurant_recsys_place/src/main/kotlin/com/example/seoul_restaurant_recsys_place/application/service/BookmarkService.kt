package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkPort
import com.example.seoul_restaurant_recsys_place.domain.Bookmarks
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

/** 저장·상한 확인은 port 메서드 하나가 한 트랜잭션으로 끝낸다 (상한 규칙은 [Bookmarks.checkCanAdd]). */
class BookmarkService(
    private val bookmarkPort: BookmarkPort,
) : BookmarkUseCase {

    override fun add(userId: Long, restaurantId: Long) = bookmarkPort.add(userId, restaurantId)

    override fun remove(userId: Long, restaurantId: Long) = bookmarkPort.remove(userId, restaurantId)

    override fun list(userId: Long): List<PlaceSummary> = bookmarkPort.findActive(userId, Bookmarks.MAX_PER_USER)
}
