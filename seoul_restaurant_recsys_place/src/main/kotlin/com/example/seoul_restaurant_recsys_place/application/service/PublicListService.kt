package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.Profile
import com.example.seoul_restaurant_recsys_place.application.port.`in`.ProfileNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListCard
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListPage
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListView
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PopularTitle
import com.example.seoul_restaurant_recsys_place.domain.PublicList
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort
import com.example.seoul_restaurant_recsys_place.domain.PublicLists
import com.example.seoul_restaurant_recsys_place.domain.TasteLevel
import com.example.seoul_restaurant_recsys_place.domain.TasteTitles

/** 규칙은 domain 의 PublicLists, 원자적이어야 하는 쓰기는 port 메서드 하나. */
class PublicListService(
    private val listPort: PublicListPort,
    private val nicknamePort: NicknamePort,
    private val myReviewPort: MyReviewPort,
) : PublicListUseCase {

    override fun page(sort: PublicListSort, after: PublicListCursor?): PublicListPage {
        val found = listPort.findPage(sort, after, PublicLists.PAGE_SIZE + 1) // 1개 더 읽어 다음 쪽이 있는지 본다
        val lists = found.take(PublicLists.PAGE_SIZE)
        val next = lists.lastOrNull()?.takeIf { found.size > lists.size }
            ?.let { PublicListCursor(it.likeCount, it.createdAt, it.folderId) }
        return PublicListPage(cards(lists), next)
    }

    override fun detail(folderId: Long, viewerId: Long?): PublicListView {
        val (list, places, liked) = listPort.findDetail(folderId, viewerId)
        return PublicListView(list, nickname(list.ownerId), places, liked, mine = list.ownerId == viewerId)
    }

    override fun like(userId: Long, folderId: Long) = listPort.like(userId, folderId)

    override fun unlike(userId: Long, folderId: Long) = listPort.unlike(userId, folderId)

    override fun report(userId: Long, folderId: Long, reason: String?) = listPort.report(userId, folderId, reason)

    override fun profile(userId: Long): Profile {
        val lists = listPort.findByOwner(userId).ifEmpty { throw ProfileNotFoundException(userId) }
        // 등급은 일기를 쓴 가게 수, 칭호는 최근 일기 100편으로 센다
        val reviews = myReviewPort.findMine(userId, null, null, MyReviewItem.MAX_LIST)
        val likes = lists.sumOf { it.likeCount }
        val cards = cards(lists)
        return Profile(
            userId = userId,
            nickname = cards.first().nickname,
            level = TasteLevel.of(myReviewPort.countPlaces(userId)),
            styleTitles = TasteTitles.of(reviews),
            popularTitles = PopularTitle.of(likes, listPort.isWeeklyTop(userId)),
            likeCount = likes,
            lists = cards,
        )
    }

    /** 닉네임은 주인을 묶어 한 번에 부른다. */
    private fun cards(lists: List<PublicList>): List<PublicListCard> {
        if (lists.isEmpty()) return emptyList()
        val nicknames = nicknamePort.findNicknames(lists.map { it.ownerId }.distinct())
        return lists.map { PublicListCard(it, PublicLists.nickname(nicknames[it.ownerId])) }
    }

    private fun nickname(ownerId: Long): String =
        PublicLists.nickname(nicknamePort.findNicknames(listOf(ownerId))[ownerId])
}
