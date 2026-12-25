package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicReviewPort
import com.example.seoul_restaurant_recsys_place.domain.PublicLists
import com.example.seoul_restaurant_recsys_place.domain.PublicReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PublicReviewPage
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.pageOf

class PublicReviewService(
    private val publicReviewPort: PublicReviewPort,
    private val nicknamePort: NicknamePort,
) : PublicReviewsUseCase {
    override fun list(restaurantId: Long, viewerId: Long?, cursor: ReviewCursor?): PublicReviewPage {
        val (reviews, next) = pageOf(publicReviewPort.findPublic(restaurantId, cursor, ReviewCursor.PAGE_SIZE + 1)) { ReviewCursor(it.visitedOn, it.id) }
        // 닉네임은 작성자를 묶어 한 번에 부른다. 실패하면 빈 맵이라 모두 기본 이름이다
        val nicknames = if (reviews.isEmpty()) emptyMap() else nicknamePort.findNicknames(reviews.map { it.userId }.distinct())
        val items = reviews.map { PublicReviewItem(it, PublicLists.nickname(nicknames[it.userId]), it.userId == viewerId) }
        return PublicReviewPage(items, next)
    }
}
