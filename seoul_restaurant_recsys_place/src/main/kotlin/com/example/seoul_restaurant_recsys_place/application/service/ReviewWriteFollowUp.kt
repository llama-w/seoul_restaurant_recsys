package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.domain.ReviewWrite
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged
import java.time.Clock
import java.time.Instant
import java.util.UUID

/** 일기 쓰기가 커밋된 뒤에 할 일: 반영 별점이 바뀌었으면 발행하고, 그 가게를 담은 타일 캐시를 지운다. 둘 다 실패해도 쓰기는 성공이다. */
class ReviewWriteFollowUp(
    private val publisher: ReviewEventPublisher,
    private val tileCache: TileCachePort,
    private val clock: Clock,
) {
    fun after(write: ReviewWrite) {
        try {
            VisitRatingChanged.of(UUID.randomUUID(), Instant.now(clock), write)?.let { publisher.publish(it) }
        } catch (_: Exception) {
            // 발행 실패는 쓰기를 실패시키지 않는다. 어댑터가 사유를 로그로 남긴다 (여기는 방어선)
        }
        try {
            // 쓰기가 reviewCount·ratingAvg·인기순을 바꿀 수 있으므로 그 음식점을 담은 타일(z 13~18)을 바로 지운다
            tileCache.evict(Tile.invalidationTargets(write.review.lng, write.review.lat))
        } catch (_: Exception) {
            // 무효화 실패는 쓰기를 실패시키지 않는다. 어댑터가 WARN 로그를 남기고 TTL이 안전망이다
        }
    }
}
