package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged

interface ReviewEventPublisher {
    /**
     * 커밋 후 발행한다. 실패(Redis 다운·타임아웃)는 어댑터가 로그로 남기고 삼킨다 (리뷰 등록을 실패시키지 않는다).
     * 지연 상한은 Redis 명령 타임아웃이다.
     */
    fun publish(event: VisitRatingChanged)
}
