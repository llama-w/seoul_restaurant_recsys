package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import com.example.seoul_restaurant_recsys_place.domain.Tile
import java.util.UUID

class CreateReviewService(
    private val reviewWritePort: ReviewWritePort,
    private val reviewEventPublisher: ReviewEventPublisher,
    private val tileCachePort: TileCachePort,
) : CreateReviewUseCase {

    override fun create(command: CreateReviewCommand): Review {
        // 저장(리뷰 + 통계 + 버튼)은 port 메서드 하나가 한 트랜잭션으로 끝낸다. 발행은 그 뒤(= 커밋 후). 버튼은 이벤트에 싣지 않는다
        val review = with(command.review) { reviewWritePort.create(command.userId, command.restaurantId, rating, content, tags) }
        try {
            reviewEventPublisher.publish(ReviewCreated.of(UUID.randomUUID(), review))
        } catch (_: Exception) {
            // 발행 실패는 등록을 실패시키지 않는다. 어댑터가 사유를 로그로 남긴다 (여기는 방어선)
        }
        try {
            // 리뷰가 reviewCount·ratingAvg·인기순을 바꾸므로 그 음식점을 담은 타일 캐시(z 13~18)를 바로 지운다
            tileCachePort.evict(Tile.invalidationTargets(review.lng, review.lat))
        } catch (_: Exception) {
            // 무효화 실패는 등록을 실패시키지 않는다. 어댑터가 WARN 로그를 남기고 TTL이 안전망이다
        }
        return review
    }
}
