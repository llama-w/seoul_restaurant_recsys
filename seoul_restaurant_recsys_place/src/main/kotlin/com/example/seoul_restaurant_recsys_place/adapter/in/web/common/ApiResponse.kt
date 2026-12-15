package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

/** 공통 응답 래퍼. `code`는 HTTP 상태코드와 같은 값이며, 응답 상태에서 만들어지므로 직접 지정하지 않는다. */
data class ApiResponse<T>(val code: Int, val result: T) {
    companion object {
        fun <T> ok(result: T) = ApiResponse(200, result)
    }
}

data class ErrorResult(val errorCode: String, val message: String)
