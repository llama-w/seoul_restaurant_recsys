package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.application.port.`in`.Profile
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListCard
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListView

data class OwnerResponse(val userId: Long, val nickname: String)

data class PublicListCardResponse(
    val folderId: Long,
    val name: String,
    val emoji: String,
    val owner: OwnerResponse,
    val placeCount: Int,
    val likeCount: Int,
    val categories: List<String>,
) {
    companion object {
        fun from(card: PublicListCard) = PublicListCardResponse(
            folderId = card.list.folderId,
            name = card.list.name,
            emoji = card.list.emoji,
            owner = OwnerResponse(card.list.ownerId, card.nickname),
            placeCount = card.list.placeCount,
            likeCount = card.list.likeCount,
            categories = card.list.categories,
        )
    }
}

data class PublicListPageResponse(val items: List<PublicListCardResponse>, val nextCursor: String?)

data class PublicListDetailResponse(
    val folderId: Long,
    val name: String,
    val emoji: String,
    val owner: OwnerResponse,
    val likeCount: Int,
    val liked: Boolean,
    val mine: Boolean,
    val places: List<PlaceResponse>,
) {
    companion object {
        fun from(view: PublicListView) = PublicListDetailResponse(
            folderId = view.list.folderId,
            name = view.list.name,
            emoji = view.list.emoji,
            owner = OwnerResponse(view.list.ownerId, view.nickname),
            likeCount = view.list.likeCount,
            liked = view.liked,
            mine = view.mine,
            places = view.places.map(PlaceResponse::from),
        )
    }
}

data class PublicListLikeResponse(val folderId: Long, val liked: Boolean, val likeCount: Int)

data class PublicListReportResponse(val folderId: Long, val reported: Boolean)

data class ProfileResponse(
    val userId: Long,
    val nickname: String,
    val level: Int,
    val styleTitles: List<String>,
    val popularTitles: List<String>,
    val likeCount: Int,
    val lists: List<PublicListCardResponse>,
) {
    companion object {
        fun from(profile: Profile) = ProfileResponse(
            userId = profile.userId,
            nickname = profile.nickname,
            level = profile.level,
            styleTitles = profile.styleTitles,
            popularTitles = profile.popularTitles.map { it.name },
            likeCount = profile.likeCount,
            lists = profile.lists.map(PublicListCardResponse::from),
        )
    }
}
