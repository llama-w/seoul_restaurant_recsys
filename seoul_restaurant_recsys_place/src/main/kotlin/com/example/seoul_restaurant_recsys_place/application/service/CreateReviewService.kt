package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.domain.Review

class CreateReviewService(
    private val reviewWritePort: ReviewWritePort,
    private val followUp: ReviewWriteFollowUp,
) : CreateReviewUseCase {

    override fun create(command: CreateReviewCommand): Review {
        // 저장(일기 + 통계 + 버튼)은 port 메서드 하나가 한 트랜잭션으로 끝낸다. 발행과 무효화는 그 뒤(= 커밋 후)
        val write = reviewWritePort.create(command.userId, command.restaurantId, command.review)
        followUp.after(write)
        return write.review
    }
}
