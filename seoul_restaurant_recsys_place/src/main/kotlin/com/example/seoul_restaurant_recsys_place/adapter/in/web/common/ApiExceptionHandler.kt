package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidFolderIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidRestaurantIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.ProfileNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.DeletedUserException
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateFolderNameException
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.BookmarkLimitException
import com.example.seoul_restaurant_recsys_place.domain.FolderLimitException
import com.example.seoul_restaurant_recsys_place.domain.FolderPlaceLimitException
import com.example.seoul_restaurant_recsys_place.domain.InvalidBoundingBoxException
import com.example.seoul_restaurant_recsys_place.domain.InvalidCursorException
import com.example.seoul_restaurant_recsys_place.domain.InvalidReportException
import com.example.seoul_restaurant_recsys_place.domain.InvalidSortException
import com.example.seoul_restaurant_recsys_place.domain.OwnListLikeException
import com.example.seoul_restaurant_recsys_place.domain.InvalidFolderException
import com.example.seoul_restaurant_recsys_place.domain.InvalidLocationQueryException
import com.example.seoul_restaurant_recsys_place.domain.InvalidPreferenceException
import com.example.seoul_restaurant_recsys_place.domain.InvalidReviewException
import com.example.seoul_restaurant_recsys_place.domain.InvalidTileException
import org.slf4j.LoggerFactory
import org.springframework.http.HttpHeaders
import org.springframework.http.HttpStatus
import org.springframework.http.HttpStatusCode
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.context.request.WebRequest
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler

/**
 * 전역 예외 핸들러. 모든 오류를 공통 래퍼(`{code, result: {errorCode, message}}`)로 바꾸고
 * 예상하지 못한 예외의 내부 정보는 응답에 싣지 않고 로그에만 남긴다.
 * Spring MVC가 던지는 표준 예외(404, 405, 잘못된 요청 등)는 부모 클래스를 거쳐 handleExceptionInternal로 모인다.
 */
@RestControllerAdvice
class ApiExceptionHandler : ResponseEntityExceptionHandler() {

    private val log = LoggerFactory.getLogger(javaClass)

    @ExceptionHandler(InvalidBoundingBoxException::class)
    fun invalidBbox(e: InvalidBoundingBoxException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_BBOX", e.message)

    @ExceptionHandler(InvalidLocationQueryException::class)
    fun invalidQuery(e: InvalidLocationQueryException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_QUERY", e.message)

    @ExceptionHandler(InvalidLimitException::class)
    fun invalidLimit(e: InvalidLimitException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_LIMIT", e.message)

    @ExceptionHandler(InvalidUserIdException::class)
    fun invalidUserId(e: InvalidUserIdException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_USER_ID", e.message)

    @ExceptionHandler(UnknownCategoryException::class)
    fun unknownCategory(e: UnknownCategoryException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_CATEGORY", e.message)

    @ExceptionHandler(InvalidPreferenceException::class)
    fun invalidPreference(e: InvalidPreferenceException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_PREFERENCE", e.message)

    @ExceptionHandler(InvalidTileException::class)
    fun invalidTile(e: InvalidTileException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_TILE", e.message)

    @ExceptionHandler(MissingUserIdException::class)
    fun authRequired(e: MissingUserIdException) = error(HttpStatus.UNAUTHORIZED, "PLACE_AUTH_REQUIRED", e.message)

    @ExceptionHandler(DeletedUserException::class)
    fun deletedUser(e: DeletedUserException) = error(HttpStatus.UNAUTHORIZED, "PLACE_AUTH_REQUIRED", e.message)

    @ExceptionHandler(InvalidRestaurantIdException::class)
    fun invalidRestaurantId(e: InvalidRestaurantIdException) =
        error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_RESTAURANT_ID", e.message)

    @ExceptionHandler(InvalidReviewException::class)
    fun invalidReview(e: InvalidReviewException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_REVIEW", e.message)

    @ExceptionHandler(RestaurantNotFoundException::class)
    fun restaurantNotFound(e: RestaurantNotFoundException) =
        error(HttpStatus.NOT_FOUND, "PLACE_RESTAURANT_NOT_FOUND", "음식점을 찾을 수 없습니다.")

    @ExceptionHandler(DuplicateReviewException::class)
    fun duplicateReview(e: DuplicateReviewException) =
        error(HttpStatus.CONFLICT, "PLACE_REVIEW_DUPLICATE", "이미 리뷰를 남긴 음식점입니다.")

    @ExceptionHandler(BookmarkLimitException::class)
    fun bookmarkLimit(e: BookmarkLimitException) = error(HttpStatus.CONFLICT, "PLACE_BOOKMARK_LIMIT", e.message)

    @ExceptionHandler(InvalidFolderException::class)
    fun invalidFolder(e: InvalidFolderException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_FOLDER", e.message)

    @ExceptionHandler(InvalidFolderIdException::class)
    fun invalidFolderId(e: InvalidFolderIdException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_FOLDER_ID", e.message)

    @ExceptionHandler(BookmarkFolderNotFoundException::class)
    fun folderNotFound(e: BookmarkFolderNotFoundException) =
        error(HttpStatus.NOT_FOUND, "PLACE_FOLDER_NOT_FOUND", "폴더를 찾을 수 없습니다.")

    @ExceptionHandler(DuplicateFolderNameException::class)
    fun duplicateFolderName(e: DuplicateFolderNameException) =
        error(HttpStatus.CONFLICT, "PLACE_FOLDER_NAME_DUPLICATE", e.message)

    @ExceptionHandler(FolderLimitException::class)
    fun folderLimit(e: FolderLimitException) = error(HttpStatus.CONFLICT, "PLACE_FOLDER_LIMIT", e.message)

    @ExceptionHandler(FolderPlaceLimitException::class)
    fun folderPlaceLimit(e: FolderPlaceLimitException) = error(HttpStatus.CONFLICT, "PLACE_FOLDER_PLACE_LIMIT", e.message)

    @ExceptionHandler(InvalidSortException::class)
    fun invalidSort(e: InvalidSortException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_SORT", e.message)

    @ExceptionHandler(InvalidCursorException::class)
    fun invalidCursor(e: InvalidCursorException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_CURSOR", e.message)

    @ExceptionHandler(InvalidReportException::class)
    fun invalidReport(e: InvalidReportException) = error(HttpStatus.BAD_REQUEST, "PLACE_INVALID_REPORT", e.message)

    @ExceptionHandler(PublicListNotFoundException::class)
    fun publicListNotFound(e: PublicListNotFoundException) =
        error(HttpStatus.NOT_FOUND, "PLACE_LIST_NOT_FOUND", "리스트를 찾을 수 없습니다.")

    @ExceptionHandler(ProfileNotFoundException::class)
    fun profileNotFound(e: ProfileNotFoundException) =
        error(HttpStatus.NOT_FOUND, "PLACE_PROFILE_NOT_FOUND", "프로필을 찾을 수 없습니다.")

    @ExceptionHandler(OwnListLikeException::class)
    fun ownListLike(e: OwnListLikeException) = error(HttpStatus.CONFLICT, "PLACE_OWN_LIST_LIKE", e.message)

    @ExceptionHandler(Exception::class)
    fun unexpected(e: Exception): ResponseEntity<Any> {
        log.error("unexpected error", e)
        return error(HttpStatus.INTERNAL_SERVER_ERROR, "PLACE_INTERNAL_ERROR", "서버 내부 오류가 발생했습니다.")
    }

    override fun handleExceptionInternal(
        ex: Exception,
        body: Any?,
        headers: HttpHeaders,
        statusCode: HttpStatusCode,
        request: WebRequest,
    ): ResponseEntity<Any>? {
        val (errorCode, message) = when (statusCode.value()) {
            404 -> "PLACE_NOT_FOUND" to "요청한 경로를 찾을 수 없습니다."
            405 -> "PLACE_METHOD_NOT_ALLOWED" to "허용되지 않는 메서드입니다."
            415 -> "PLACE_UNSUPPORTED_MEDIA_TYPE" to "지원하지 않는 미디어 타입입니다."
            in 400..499 -> "PLACE_BAD_REQUEST" to "요청 형식이 올바르지 않습니다."
            else -> {
                log.error("unexpected framework error", ex)
                "PLACE_INTERNAL_ERROR" to "서버 내부 오류가 발생했습니다."
            }
        }
        return ResponseEntity.status(statusCode).headers(headers).body(ApiResponse(statusCode.value(), ErrorResult(errorCode, message)))
    }

    private fun error(status: HttpStatus, errorCode: String, message: String?): ResponseEntity<Any> =
        ResponseEntity.status(status).body(ApiResponse(status.value(), ErrorResult(errorCode, message ?: errorCode)))
}
