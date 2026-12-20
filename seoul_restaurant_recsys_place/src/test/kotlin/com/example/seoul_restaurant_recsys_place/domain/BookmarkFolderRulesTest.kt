package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/** 즐겨찾기 폴더 규칙 (spec/features/place-bookmark-folders.md "데이터"). */
class BookmarkFolderRulesTest {

    @Test
    fun `그림과 공개 여부를 안 주면 📁 와 PRIVATE`() {
        val folder = NewBookmarkFolder.of(name = "부산 여행", emoji = null, visibility = null)

        assertEquals("📁", folder.emoji)
        assertEquals(FolderVisibility.PRIVATE, folder.visibility)
    }

    @Test
    fun `이름은 앞뒤 공백을 지우고 20자까지 된다`() {
        val name = "가".repeat(20)

        assertEquals(name, NewBookmarkFolder.of("  $name  ", null, null).name)
    }

    @Test
    fun `이름 길이는 글자(코드 포인트)로 센다`() {
        val name = "🍜".repeat(20)

        assertEquals(name, NewBookmarkFolder.of(name, null, null).name)
    }

    @Test
    fun `이름이 비거나 공백뿐이거나 21자면 InvalidFolderException`() {
        listOf("", "   ", "가".repeat(21)).forEach {
            assertFailsWith<InvalidFolderException> { NewBookmarkFolder.of(it, null, null) }
        }
    }

    @Test
    fun `공개 여부는 PUBLIC 과 PRIVATE 만 된다`() {
        assertEquals(FolderVisibility.PUBLIC, NewBookmarkFolder.of("a", null, "PUBLIC").visibility)
        assertEquals(FolderVisibility.PRIVATE, NewBookmarkFolder.of("a", null, "PRIVATE").visibility)
        listOf("public", "FRIENDS", "").forEach {
            assertFailsWith<InvalidFolderException> { NewBookmarkFolder.of("a", null, it) }
        }
    }

    @Test
    fun `그림은 여러 코드 포인트로 된 그림 문자 하나도 된다`() {
        listOf("🍜", "👨‍👩‍👧‍👦", "🇰🇷", "❤️", "👍🏽", "1️⃣").forEach {
            assertEquals(it, NewBookmarkFolder.of("a", it, null).emoji)
        }
    }

    @Test
    fun `그림이 글자이거나 두 개면 InvalidFolderException`() {
        listOf("a", "가", "1", "🍜🍣", "🍜a").forEach {
            assertFailsWith<InvalidFolderException> { NewBookmarkFolder.of("a", it, null) }
        }
    }

    @Test
    fun `바꾸기는 안 준 값을 null 로 두고, 빈 그림은 📁`() {
        val change = BookmarkFolderChange.of(name = null, emoji = "", visibility = null)

        assertNull(change.name)
        assertNull(change.visibility)
        assertEquals("📁", change.emoji)
        assertNull(BookmarkFolderChange.of(null, null, null).emoji)
    }

    @Test
    fun `바꾸기도 같은 이름 규칙을 쓴다`() {
        assertFailsWith<InvalidFolderException> { BookmarkFolderChange.of(" ", null, null) }
    }

    @Test
    fun `폴더 49개면 만들 수 있고 50개면 FolderLimitException`() {
        BookmarkFolders.checkCanCreate(folderCount = 49)

        assertFailsWith<FolderLimitException> { BookmarkFolders.checkCanCreate(folderCount = 50) }
    }

    @Test
    fun `폴더 안 500곳에 새 가게를 더하면 FolderPlaceLimitException, 이미 있는 가게는 된다`() {
        BookmarkFolders.checkCanAddPlace(alreadyIn = false, placeCount = 499)
        BookmarkFolders.checkCanAddPlace(alreadyIn = true, placeCount = 500)

        assertFailsWith<FolderPlaceLimitException> { BookmarkFolders.checkCanAddPlace(alreadyIn = false, placeCount = 500) }
    }
}
