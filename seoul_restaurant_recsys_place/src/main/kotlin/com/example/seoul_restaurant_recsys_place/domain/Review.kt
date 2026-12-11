package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import java.util.UUID

class InvalidReviewException(message: String) : RuntimeException(message)

/**
 * 등록할 리뷰 입력. rating은 1~5, content는 앞뒤 공백 제거 후 0~1000자(유니코드 코드 포인트, 이모지 1개 = 1자)이며 비면 null로 정규화한다.
 * tags는 선택 버튼 코드 (중복은 하나로, 모르는 코드는 오류, 없으면 빈 집합).
 */
class NewReview private constructor(val rating: Int, val content: String?, val tags: Set<ReviewTag>) {

    companion object {
        const val MIN_RATING = 1
        const val MAX_RATING = 5
        const val MAX_CONTENT_LENGTH = 1000

        fun of(rating: Int?, content: String?, tags: List<String> = emptyList()): NewReview {
            if (rating == null || rating !in MIN_RATING..MAX_RATING) {
                throw InvalidReviewException("rating은 $MIN_RATING~$MAX_RATING 사이의 정수여야 합니다.")
            }
            val normalized = content?.trim()?.ifEmpty { null }
            if (normalized != null && normalized.codePointCount(0, normalized.length) > MAX_CONTENT_LENGTH) {
                throw InvalidReviewException("content는 ${MAX_CONTENT_LENGTH}자 이하여야 합니다.")
            }
            return NewReview(rating, normalized, ReviewTags.parse(tags))
        }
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
