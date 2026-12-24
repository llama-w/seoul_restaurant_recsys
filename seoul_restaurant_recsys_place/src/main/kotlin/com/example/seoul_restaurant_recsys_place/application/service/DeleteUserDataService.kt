package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.DeleteUserDataUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.port.out.UserDataPort
import com.example.seoul_restaurant_recsys_place.domain.Tile

class DeleteUserDataService(
    private val userDataPort: UserDataPort,
    private val tileCachePort: TileCachePort,
) : DeleteUserDataUseCase {

    override fun delete(userId: Long) {
        val reviewed = userDataPort.deleteAll(userId)
        try {
            tileCachePort.evict(reviewed.flatMap { (lng, lat) -> Tile.invalidationTargets(lng, lat) }.distinct())
        } catch (_: Exception) {
            // 삭제는 이미 커밋됐다. 어댑터가 WARN 로그를 남기고 TTL이 안전망이다 (CreateReviewService 와 같음)
        }
    }
}
