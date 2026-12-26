package com.example.seoul_restaurant_recsys_place.application.port.`in`

/** 탈퇴한 유저의 데이터를 모두 지운다. 여러 번 불러도 결과가 같다. */
fun interface DeleteUserDataUseCase {
    fun delete(userId: Long)
}
