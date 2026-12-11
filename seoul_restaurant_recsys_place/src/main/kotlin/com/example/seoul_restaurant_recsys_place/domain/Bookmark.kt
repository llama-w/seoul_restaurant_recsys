package com.example.seoul_restaurant_recsys_place.domain

class BookmarkLimitException : RuntimeException("즐겨찾기는 ${Bookmarks.MAX_PER_USER}곳까지 저장할 수 있습니다.")

/** 즐겨찾기 규칙 (spec/features/place-bookmarks.md "API"). */
object Bookmarks {
    const val MAX_PER_USER = 500

    /** 새 가게를 더해 [MAX_PER_USER]를 넘으면 [BookmarkLimitException]. 이미 저장한 가게는 몇 곳이든 된다 (멱등). */
    fun checkCanAdd(alreadySaved: Boolean, savedCount: Int) {
        if (!alreadySaved && savedCount >= MAX_PER_USER) throw BookmarkLimitException()
    }
}
