package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertFailsWith

/** 즐겨찾기 500곳 상한 (spec/features/place-bookmarks.md "API"). */
class BookmarkRulesTest {

    @Test
    fun `499곳이면 하나 더 저장할 수 있다`() {
        Bookmarks.checkCanAdd(alreadySaved = false, savedCount = 499)
    }

    @Test
    fun `500곳에서 새 가게를 더하면 BookmarkLimitException`() {
        assertFailsWith<BookmarkLimitException> { Bookmarks.checkCanAdd(alreadySaved = false, savedCount = 500) }
    }

    @Test
    fun `500곳이어도 이미 저장한 가게를 다시 저장하는 것은 된다`() {
        Bookmarks.checkCanAdd(alreadySaved = true, savedCount = 500)
    }
}
