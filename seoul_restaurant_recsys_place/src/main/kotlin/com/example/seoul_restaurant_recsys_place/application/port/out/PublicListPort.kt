package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.PublicList
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListDetail
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort

/** 없거나 비공개인 폴더. */
class PublicListNotFoundException(val folderId: Long) : RuntimeException("public list $folderId not found")

/**
 * "보이는 리스트"는 공개이고, 영업 중인 가게가 1곳 이상이고, 신고가 [com.example.seoul_restaurant_recsys_place.domain.PublicLists.REPORT_HIDE_COUNT] 미만인 폴더다.
 * 상세·좋아요·신고는 공개 폴더면 된다. 없거나 비공개면 [PublicListNotFoundException].
 */
interface PublicListPort {
    /** 보이는 리스트를 [after] 다음부터 [limit]개. */
    fun findPage(sort: PublicListSort, after: PublicListCursor?, limit: Int): List<PublicList>

    fun findDetail(folderId: Long, viewerId: Long?): PublicListDetail

    /** 멱등. 내 리스트면 OwnListLikeException. 좋아요 수를 돌려준다. */
    fun like(userId: Long, folderId: Long): Int

    /** 멱등. 내 리스트면 OwnListLikeException. 좋아요 수를 돌려준다. */
    fun unlike(userId: Long, folderId: Long): Int

    /** 같은 사람이 다시 신고하면 그대로 둔다. */
    fun report(userId: Long, folderId: Long, reason: String?)

    /** 그 사람의 보이는 리스트, 최신순. */
    fun findByOwner(ownerId: Long): List<PublicList>

    /** 최근 7일에 받은 좋아요 상위 10명(3개 이상)에 드는가. */
    fun isWeeklyTop(ownerId: Long): Boolean
}
