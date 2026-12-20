package com.example.seoul_restaurant_recsys_place.application.port.out

/** auth 가 가진 닉네임. */
interface NicknamePort {
    /** [userIds]는 50개까지. 모르는 id 는 빠지고, auth 가 응답하지 않으면 빈 맵 (예외를 던지지 않는다). */
    fun findNicknames(userIds: List<Long>): Map<Long, String>
}
