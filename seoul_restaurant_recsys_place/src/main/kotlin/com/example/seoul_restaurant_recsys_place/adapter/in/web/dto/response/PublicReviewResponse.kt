package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.PublicReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PublicReviewPage

data class PublicReviewListResponse(val items: List<PublicReviewResponse>, val nextCursor: String?) {
    companion object {
        fun from(page: PublicReviewPage) = PublicReviewListResponse(page.items.map(PublicReviewResponse::from), page.nextCursor?.encode())
    }
}

data class ReviewAuthorResponse(val userId: Long, val nickname: String)

/** 가게의 공개 일기 한 편. mine은 로그인한 본인 일기면 true. */
data class PublicReviewResponse(
    val id: Long,
    val author: ReviewAuthorResponse,
    val rating: Int,
    val content: String?,
    val tags: List<String>,
    val visitedOn: String,
    val mine: Boolean,
) {
    companion object {
        fun from(item: PublicReviewItem) = PublicReviewResponse(
            id = item.review.id,
            author = ReviewAuthorResponse(item.review.userId, item.nickname),
            rating = item.review.rating,
            content = item.review.content,
            tags = item.review.tags.map { it.name },
            visitedOn = item.review.visitedOn.toString(),
            mine = item.mine,
        )
    }
}
