package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.domain.InvalidBoundingBoxException
import jakarta.servlet.http.HttpServletRequest
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.RestControllerAdvice

data class ErrorResponse(val code: String, val message: String, val requestId: String?)

@RestControllerAdvice
class ApiExceptionHandler {

    @ExceptionHandler(InvalidBoundingBoxException::class)
    fun invalidBbox(e: InvalidBoundingBoxException, request: HttpServletRequest) =
        badRequest("PLACE_INVALID_BBOX", e.message, request)

    @ExceptionHandler(InvalidLimitException::class)
    fun invalidLimit(e: InvalidLimitException, request: HttpServletRequest) =
        badRequest("PLACE_INVALID_LIMIT", e.message, request)

    @ExceptionHandler(UnknownCategoryException::class)
    fun unknownCategory(e: UnknownCategoryException, request: HttpServletRequest) =
        badRequest("PLACE_INVALID_CATEGORY", e.message, request)

    private fun badRequest(code: String, message: String?, request: HttpServletRequest) =
        ResponseEntity.status(HttpStatus.BAD_REQUEST).body(
            ErrorResponse(code, message ?: code, request.getAttribute(RequestIdFilter.ATTRIBUTE) as String?)
        )
}
