package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.PopularTitle
import com.example.seoul_restaurant_recsys_place.domain.PublicList
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort

/** 보이는 공개 리스트가 없는 사람. */
class ProfileNotFoundException(val userId: Long) : RuntimeException("profile $userId not found")

data class PublicListCard(val list: PublicList, val nickname: String)

/** [next]는 다음 쪽이 없으면 null. */
data class PublicListPage(val items: List<PublicListCard>, val next: PublicListCursor?)

data class PublicListView(
    val list: PublicList,
    val nickname: String,
    val places: List<PlaceSummary>,
    val liked: Boolean,
    val mine: Boolean,
)

/** 리뷰 수는 [level]로만 나타난다. */
data class Profile(
    val userId: Long,
    val nickname: String,
    val level: Int,
    val styleTitles: List<String>,
    val popularTitles: List<PopularTitle>,
    val likeCount: Int,
    val lists: List<PublicListCard>,
)

/**
 * 공개 맛집 리스트 (spec/features/place-public-lists.md).
 * 없거나 비공개인 폴더는 [com.example.seoul_restaurant_recsys_place.application.port.out.PublicListNotFoundException].
 */
interface PublicListUseCase {
    fun page(sort: PublicListSort, after: PublicListCursor?): PublicListPage

    fun detail(folderId: Long, viewerId: Long?): PublicListView

    /** 좋아요 수를 돌려준다. */
    fun like(userId: Long, folderId: Long): Int

    /** 좋아요 수를 돌려준다. */
    fun unlike(userId: Long, folderId: Long): Int

    fun report(userId: Long, folderId: Long, reason: String?)

    fun profile(userId: Long): Profile
}
