package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated

interface ReviewEventPublisher {
    /** 비동기로 발행한다. 실패는 어댑터가 로그로 남기고 삼킨다 (리뷰 등록을 실패시키지 않는다). */
    fun publish(event: ReviewCreated)
}
