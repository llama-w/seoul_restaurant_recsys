package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.request.PreferenceRequest
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidFolderIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidRestaurantIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidUserIdException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolderChange
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.InvalidBoundingBoxException
import com.example.seoul_restaurant_recsys_place.domain.InvalidFolderException
import com.example.seoul_restaurant_recsys_place.domain.InvalidPreferenceException
import com.example.seoul_restaurant_recsys_place.domain.InvalidReportException
import com.example.seoul_restaurant_recsys_place.domain.InvalidReviewException
import com.example.seoul_restaurant_recsys_place.domain.NewBookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.PublicLists
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import java.time.LocalDate
import tools.jackson.core.JacksonException
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper

// 파라미터를 문자열로 받아 직접 파싱한다: 형식 오류도 스펙의 오류 코드로 응답하기 위해서

internal fun parseBbox(raw: String?): BoundingBox {
    val parts = raw?.split(",")?.map { it.trim().toDoubleOrNull() }
    if (parts == null || parts.size != 4 || parts.any { it == null }) {
        throw InvalidBoundingBoxException("bbox는 minLng,minLat,maxLng,maxLat 형식의 숫자 4개여야 합니다.")
    }
    return BoundingBox(parts[0]!!, parts[1]!!, parts[2]!!, parts[3]!!)
}

/** 형식과 범위를 여기서 함께 검사한다: 뒤따르는 X-User-Id 검증보다 limit 오류가 먼저 나가야 한다. */
internal fun parseLimit(raw: String): Int {
    val limit = raw.toIntOrNull() ?: throw InvalidLimitException("limit은 정수여야 합니다.")
    if (limit !in 1..SearchPlacesQuery.MAX_LIMIT) {
        throw InvalidLimitException("limit은 1~${SearchPlacesQuery.MAX_LIMIT} 사이여야 합니다.")
    }
    return limit
}

private val POSITIVE_DECIMAL = Regex("[1-9][0-9]*")

/** 십진 양의 정수만 받는다 (부호, 공백, 앞자리 0, Long 초과는 거부). */
internal fun parseUserId(raw: String): Long =
    raw.takeIf { POSITIVE_DECIMAL.matches(it) }?.toLongOrNull()
        ?: throw InvalidUserIdException("X-User-Id는 양의 정수여야 합니다.")

/** 경로의 음식점 id. X-User-Id와 같은 규칙 (십진 양의 정수, Long 범위). */
internal fun parseRestaurantId(raw: String): Long =
    raw.takeIf { POSITIVE_DECIMAL.matches(it) }?.toLongOrNull()
        ?: throw InvalidRestaurantIdException("음식점 id는 양의 정수여야 합니다.")

/**
 * 일기 쓰기 본문 `{"rating": 1~5 정수, "content": 문자열|null, "tags": [버튼 코드]|null,
 * "visitedOn": "YYYY-MM-DD"|null, "visibility": "PRIVATE"|"PUBLIC"|null}`. 형식 오류는 모두 PLACE_INVALID_REVIEW.
 */
internal fun parseNewReview(jsonMapper: JsonMapper, raw: String?, today: LocalDate): NewReview {
    val node = reviewBody(jsonMapper, raw)
    val rating = reviewRating(node.get("rating")) ?: throw InvalidReviewException("rating은 1~5 사이의 정수여야 합니다.")
    return NewReview.of(
        rating,
        reviewString(node.get("content"), "content"),
        reviewTags(node.get("tags")) ?: emptyList(),
        reviewString(node.get("visitedOn"), "visitedOn"),
        reviewString(node.get("visibility"), "visibility"),
        today,
    )
}

/** 일기 고치기 본문. 쓰기와 같은 필드이고 모두 선택이다. content는 키가 없으면 그대로, null이면 지운다. rating은 null을 받지 않는다. */
internal fun parseReviewPatch(jsonMapper: JsonMapper, raw: String?, today: LocalDate): ReviewPatch {
    val node = reviewBody(jsonMapper, raw)
    val ratingNode = node.get("rating")
    val rating = ratingNode?.let { reviewRating(it) ?: throw InvalidReviewException("rating은 1~5 사이의 정수여야 합니다.") }
    return ReviewPatch.of(
        rating = rating,
        contentGiven = node.has("content"),
        content = reviewString(node.get("content"), "content"),
        tags = reviewTags(node.get("tags")),
        visitedOn = reviewString(node.get("visitedOn"), "visitedOn"),
        visibility = reviewString(node.get("visibility"), "visibility"),
        today = today,
    )
}

private fun reviewBody(jsonMapper: JsonMapper, raw: String?): JsonNode {
    val node = try {
        raw?.takeIf { it.isNotBlank() }?.let { jsonMapper.readTree(it) }
    } catch (_: JacksonException) {
        null
    }
    if (node == null || !node.isObject) throw InvalidReviewException("본문은 JSON 객체여야 합니다.")
    return node
}

/** 정수 rating. 문자열 "5" 같은 다른 타입이면 null (호출한 쪽이 오류로 바꾼다). */
private fun reviewRating(node: JsonNode?): Int? =
    node?.takeIf { it.isIntegralNumber && it.canConvertToInt() }?.intValue()

/** 없거나 null이면 null, 문자열이 아니면 오류. */
private fun reviewString(node: JsonNode?, field: String): String? = when {
    node == null || node.isNull -> null
    node.isString -> node.stringValue()
    else -> throw InvalidReviewException("${field}는 문자열이어야 합니다.")
}

/** 없거나 null이면 null, 문자열 배열이 아니면 오류. */
private fun reviewTags(node: JsonNode?): List<String>? = when {
    node == null || node.isNull -> null
    node.isArray -> (0 until node.size()).map { i ->
        node.get(i).takeIf { it.isString }?.stringValue() ?: throw InvalidReviewException("tags는 문자열 배열이어야 합니다.")
    }
    else -> throw InvalidReviewException("tags는 문자열 배열이어야 합니다.")
}

/** 취향 본문 `{"likes": [문자열], "dislikes": [문자열]}` (둘 다 필수). 형식 오류는 모두 PLACE_INVALID_PREFERENCE. */
internal fun parsePreferenceRequest(jsonMapper: JsonMapper, raw: String?): PreferenceRequest {
    val node = try {
        raw?.takeIf { it.isNotBlank() }?.let { jsonMapper.readTree(it) }
    } catch (_: JacksonException) {
        null
    }
    if (node == null || !node.isObject) throw InvalidPreferenceException("본문은 JSON 객체여야 합니다.")
    fun codes(field: String): List<String> {
        val array = node.get(field)?.takeIf { it.isArray }
            ?: throw InvalidPreferenceException("${field}는 음식 코드 배열이어야 합니다.")
        return (0 until array.size()).map { i ->
            array.get(i).takeIf { it.isString }?.stringValue()
                ?: throw InvalidPreferenceException("${field}는 음식 코드 배열이어야 합니다.")
        }
    }
    return PreferenceRequest(codes("likes"), codes("dislikes"))
}

/** 폴더 id. 음식점 id와 같은 규칙. */
internal fun parseFolderId(raw: String): Long =
    raw.takeIf { POSITIVE_DECIMAL.matches(it) }?.toLongOrNull()
        ?: throw InvalidFolderIdException("폴더 id는 양의 정수여야 합니다.")

/** 폴더 만들기 본문 `{"name": 문자열, "emoji"?: 문자열, "visibility"?: "PRIVATE"|"PUBLIC"}`. 형식 오류는 모두 PLACE_INVALID_FOLDER. */
internal fun parseNewFolder(jsonMapper: JsonMapper, raw: String?): NewBookmarkFolder {
    val field = folderFields(jsonMapper, raw)
    val name = field("name") ?: throw InvalidFolderException("name은 필수입니다.")
    return NewBookmarkFolder.of(name, field("emoji"), field("visibility"))
}

/** 폴더 바꾸기 본문. 없거나 null 인 필드는 바꾸지 않는다. */
internal fun parseFolderChange(jsonMapper: JsonMapper, raw: String?): BookmarkFolderChange {
    val field = folderFields(jsonMapper, raw)
    return BookmarkFolderChange.of(field("name"), field("emoji"), field("visibility"))
}

/** 본문 객체의 문자열 필드를 읽는 함수. 없거나 null 이면 null. */
private fun folderFields(jsonMapper: JsonMapper, raw: String?): (String) -> String? {
    val node = try {
        raw?.takeIf { it.isNotBlank() }?.let { jsonMapper.readTree(it) }
    } catch (_: JacksonException) {
        null
    }
    if (node == null || !node.isObject) throw InvalidFolderException("본문은 JSON 객체여야 합니다.")
    return { name ->
        node.get(name)?.takeUnless { it.isNull }?.let {
            if (!it.isString) throw InvalidFolderException("${name}는 문자열이어야 합니다.")
            it.stringValue()
        }
    }
}

/** 프로필 경로의 유저 id. X-User-Id와 같은 규칙. */
internal fun parseProfileUserId(raw: String): Long =
    raw.takeIf { POSITIVE_DECIMAL.matches(it) }?.toLongOrNull()
        ?: throw InvalidUserIdException("userId는 양의 정수여야 합니다.")

/** 신고 본문 `{"reason"?: 문자열}`. 본문은 없어도 된다. 형식 오류는 모두 PLACE_INVALID_REPORT. */
internal fun parseReportReason(jsonMapper: JsonMapper, raw: String?): String? {
    if (raw.isNullOrBlank()) return null
    val node = try {
        jsonMapper.readTree(raw)
    } catch (_: JacksonException) {
        null
    }
    if (node == null || !node.isObject) throw InvalidReportException("본문은 JSON 객체여야 합니다.")
    val reason = node.get("reason")?.takeUnless { it.isNull } ?: return null
    if (!reason.isString) throw InvalidReportException("reason은 문자열이어야 합니다.")
    return PublicLists.reportReason(reason.stringValue())
}

/** 경로의 일기 id. 양의 정수가 아니면 없는 일기와 같게 PLACE_REVIEW_NOT_FOUND (스펙에 없는 에러 코드를 만들지 않는다). */
internal fun parseReviewId(raw: String): Long =
    raw.takeIf { POSITIVE_DECIMAL.matches(it) }?.toLongOrNull()
        ?: throw ReviewNotFoundException(0)
