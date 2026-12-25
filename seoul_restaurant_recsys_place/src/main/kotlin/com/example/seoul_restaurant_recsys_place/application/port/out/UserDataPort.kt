package com.example.seoul_restaurant_recsys_place.application.port.out

/** 탈퇴한 유저가 남은 액세스 토큰으로 쓰기를 시도했다. 유저별 쓰기 port 들이 던진다. */
class DeletedUserException : RuntimeException("로그인이 필요합니다.")

interface UserDataPort {
    /**
     * 한 트랜잭션으로 유저를 탈퇴로 표시하고 그 유저의 데이터를 모두 지우고 리뷰했던 음식점의 restaurant_stat 을 재집계한다.
     * 그 뒤 그 유저의 쓰기는 [DeletedUserException]. 리뷰했던 음식점들의 좌표(lng, lat)를 돌려준다.
     */
    fun deleteAll(userId: Long): List<Pair<Double, Double>>
}
