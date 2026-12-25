package com.example.seoul_restaurant_recsys_place.domain

import java.time.Clock
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.ResolverStyle
import java.util.UUID

class InvalidReviewException(message: String) : RuntimeException(message)

/** 일기 공개 여부. 비공개 일기도 이름 없이 집계와 추천에 들어간다. */
enum class Visibility {
    PRIVATE, PUBLIC;

    companion object {
        fun parse(raw: String?): Visibility? = raw?.let { code ->
            entries.firstOrNull { it.name == code } ?: throw InvalidReviewException("visibility는 PRIVATE 또는 PUBLIC이어야 합니다.")
        }
    }
}

/** 간 날짜 규칙: 2000-01-01부터 오늘(Asia/Seoul)까지, 형식은 YYYY-MM-DD. */
object VisitDates {
    val MIN: LocalDate = LocalDate.of(2000, 1, 1)
    val ZONE: ZoneId = ZoneId.of("Asia/Seoul")
    private val FORMAT = DateTimeFormatter.ofPattern("uuuu-MM-dd").withResolverStyle(ResolverStyle.STRICT)

    fun today(clock: Clock): LocalDate = LocalDate.now(clock.withZone(ZONE))

    fun parse(raw: String?, today: LocalDate): LocalDate? = raw?.let {
        val date = try {
            LocalDate.parse(it, FORMAT)
        } catch (_: DateTimeParseException) {
            throw InvalidReviewException("visitedOn은 YYYY-MM-DD 형식이어야 합니다.")
        }
        check(date, today)
    }

    fun check(date: LocalDate, today: LocalDate): LocalDate {
        if (date < MIN || date > today) throw InvalidReviewException("visitedOn은 ${MIN}부터 오늘까지여야 합니다.")
        return date
    }
}

private object ReviewFields {
    const val MIN_RATING = 1
    const val MAX_RATING = 5
    const val MAX_CONTENT_LENGTH = 1000

    fun rating(rating: Int?): Int {
        if (rating == null || rating !in MIN_RATING..MAX_RATING) {
            throw InvalidReviewException("rating은 $MIN_RATING~$MAX_RATING 사이의 정수여야 합니다.")
        }
        return rating
    }

    /** 앞뒤 공백 제거 후 0~1000자(유니코드 코드 포인트, 이모지 1개 = 1자). 비면 null. */
    fun content(content: String?): String? {
        val normalized = content?.trim()?.ifEmpty { null }
        if (normalized != null && normalized.codePointCount(0, normalized.length) > MAX_CONTENT_LENGTH) {
            throw InvalidReviewException("content는 ${MAX_CONTENT_LENGTH}자 이하여야 합니다.")
        }
        return normalized
    }
}

/**
 * 쓸 일기 입력. rating은 1~5, content는 [ReviewFields.content] 규칙, tags는 선택 버튼 코드 (중복은 하나로, 모르는 코드는 오류).
 * visitedOn은 생략하면 오늘(Asia/Seoul), visibility는 생략하면 PRIVATE.
 */
class NewReview private constructor(
    val rating: Int,
    val content: String?,
    val tags: Set<ReviewTag>,
    val visitedOn: LocalDate,
    val visibility: Visibility,
) {

    companion object {
        const val MIN_RATING = ReviewFields.MIN_RATING
        const val MAX_RATING = ReviewFields.MAX_RATING
        const val MAX_CONTENT_LENGTH = ReviewFields.MAX_CONTENT_LENGTH

        fun of(
            rating: Int?,
            content: String?,
            tags: List<String> = emptyList(),
            visitedOn: String? = null,
            visibility: String? = null,
            today: LocalDate = LocalDate.now(VisitDates.ZONE),
        ): NewReview = NewReview(
            ReviewFields.rating(rating),
            ReviewFields.content(content),
            ReviewTags.parse(tags),
            VisitDates.parse(visitedOn, today) ?: today,
            Visibility.parse(visibility) ?: Visibility.PRIVATE,
        )
    }
}

/**
 * 내 일기 고치기 입력. null인 필드는 바꾸지 않는다. content만 "키 없음"(contentGiven=false, 그대로)과
 * "null 또는 빈 문자열"(지움)을 나눈다. 빈 tags는 태그를 모두 지운다.
 */
data class ReviewPatch(
    val rating: Int?,
    val contentGiven: Boolean,
    val content: String?,
    val tags: Set<ReviewTag>?,
    val visitedOn: LocalDate?,
    val visibility: Visibility?,
) {
    /** 반영 별점(가장 최근 방문의 별점)이 바뀔 수 있는 고치기인가. */
    val touchesRating: Boolean get() = rating != null || visitedOn != null

    companion object {
        fun of(
            rating: Int?,
            contentGiven: Boolean,
            content: String?,
            tags: List<String>?,
            visitedOn: String?,
            visibility: String?,
            today: LocalDate,
        ) = ReviewPatch(
            rating = rating?.let { ReviewFields.rating(it) },
            contentGiven = contentGiven,
            content = if (contentGiven) ReviewFields.content(content) else null,
            tags = tags?.let { ReviewTags.parse(it) },
            visitedOn = VisitDates.parse(visitedOn, today),
            visibility = Visibility.parse(visibility),
        )
    }
}

/** 저장된 리뷰. lng, lat은 음식점 좌표 (리뷰 후 타일 캐시 무효화에 쓴다. 응답에는 싣지 않는다). */
data class Review(
    val id: Long,
    val restaurantId: Long,
    val userId: Long,
    val rating: Int,
    val content: String?,
    val createdAt: Instant,
    val lng: Double,
    val lat: Double,
)

/**
 * 리뷰 등록 이벤트 (`contracts/events/place.review-created.json`). 본문(content)은 싣지 않는다.
 * requestId는 발행 어댑터가 요청 문맥에서 채운다.
 */
data class ReviewCreated(
    val eventId: UUID,
    val occurredAt: Instant,
    val reviewId: Long,
    val userId: Long,
    val restaurantId: Long,
    val rating: Int,
) {
    companion object {
        fun of(eventId: UUID, review: Review) = ReviewCreated(
            eventId = eventId,
            occurredAt = review.createdAt,
            reviewId = review.id,
            userId = review.userId,
            restaurantId = review.restaurantId,
            rating = review.rating,
        )
    }
}

/** 일기 쓰기·고치기·지우기 결과. ratingBefore/After는 그 사람·가게의 반영 별점 (일기가 없으면 null). 지우기면 review는 지운 행이다. */
data class ReviewWrite(val review: Review, val ratingBefore: Int?, val ratingAfter: Int?)

/**
 * 반영 별점이 바뀌었다는 이벤트 (`contracts/events/place.visit-rating-changed.json`). 일기 본문은 싣지 않는다.
 * rating이 null이면 그 가게의 일기가 모두 지워졌다. requestId는 발행 어댑터가 요청 문맥에서 채운다.
 */
data class VisitRatingChanged(
    val eventId: UUID,
    val occurredAt: Instant,
    val userId: Long,
    val restaurantId: Long,
    val rating: Int?,
) {
    companion object {
        /** 반영 별점이 그대로면 null (발행하지 않는다). */
        fun of(eventId: UUID, occurredAt: Instant, write: ReviewWrite): VisitRatingChanged? =
            if (write.ratingBefore == write.ratingAfter) null
            else VisitRatingChanged(eventId, occurredAt, write.review.userId, write.review.restaurantId, write.ratingAfter)
    }
}
