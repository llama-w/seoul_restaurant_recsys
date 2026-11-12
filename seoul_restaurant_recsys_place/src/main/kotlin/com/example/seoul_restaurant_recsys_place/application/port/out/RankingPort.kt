package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.Ranking

interface RankingPort {
    /** 후보 ID(인기순)를 유저 취향 순으로 정렬한다. 실패해도 예외를 던지지 않고 입력 순서의 POPULARITY 를 돌려준다. */
    fun rank(userId: Long, candidateIds: List<Long>): Ranking
}
