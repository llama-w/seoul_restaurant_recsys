package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import java.util.UUID

class CreateReviewService(
    private val reviewWritePort: ReviewWritePort,
    private val reviewEventPublisher: ReviewEventPublisher,
) : CreateReviewUseCase {

    override fun create(command: CreateReviewCommand): Review {
        // 저장(리뷰 + 통계)은 port 메서드 하나가 한 트랜잭션으로 끝낸다. 발행은 그 뒤(= 커밋 후)
        val review = reviewWritePort.create(command.userId, command.restaurantId, command.review.rating, command.review.content)
        try {
            reviewEventPublisher.publish(ReviewCreated.of(UUID.randomUUID(), review))
        } catch (_: Exception) {
            // 발행 실패는 등록을 실패시키지 않는다. 어댑터가 사유를 로그로 남긴다 (여기는 방어선)
        }
        return review
    }
}
