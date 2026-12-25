package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.ProfileNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListPort
import com.example.seoul_restaurant_recsys_place.application.service.PublicListService
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.TasteLevel
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.PopularTitle
import com.example.seoul_restaurant_recsys_place.domain.PublicList
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListDetail
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class PublicListServiceTest {

    private fun list(id: Long, owner: Long = 100 + id, likes: Int = 0) =
        PublicList(id, owner, "l$id", "📁", likes, placeCount = 1, categories = listOf("CAFE"), createdAt = Instant.ofEpochSecond(id))

    private class FakeLists(
        var all: List<PublicList> = emptyList(),
        var weeklyTop: Boolean = false,
    ) : PublicListPort {
        var requestedLimit = 0
        var detail: PublicListDetail? = null

        override fun findPage(sort: PublicListSort, after: PublicListCursor?, limit: Int): List<PublicList> {
            requestedLimit = limit
            return all.take(limit)
        }

        override fun findDetail(folderId: Long, viewerId: Long?) = detail!!
        override fun like(userId: Long, folderId: Long) = 1
        override fun unlike(userId: Long, folderId: Long) = 0
        override fun report(userId: Long, folderId: Long, reason: String?) = Unit
        override fun findByOwner(ownerId: Long) = all
        override fun isWeeklyTop(ownerId: Long) = weeklyTop
    }

    private class FakeNicknames(private val names: Map<Long, String>) : NicknamePort {
        val calls = mutableListOf<List<Long>>()

        override fun findNicknames(userIds: List<Long>): Map<Long, String> {
            calls += userIds
            return names
        }
    }

    private val noReviews = object : MyReviewPort {
        override fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int) = emptyList<MyReviewItem>()
        override fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace> = error("unused")
        override fun countPlaces(userId: Long) = 0
    }

    @Test
    fun `한 쪽은 20개이고 닉네임은 중복 없이 한 번에 부른다`() {
        val lists = FakeLists((1L..21L).map { list(it, owner = if (it % 2 == 0L) 5 else 6) })
        val nicknames = FakeNicknames(mapOf(5L to "판다"))
        val service = PublicListService(lists, nicknames, noReviews)

        val page = service.page(PublicListSort.RECENT, after = null)

        assertEquals(21, lists.requestedLimit)
        assertEquals(20, page.items.size)
        assertEquals(listOf(listOf(6L, 5L)), nicknames.calls)
        assertEquals("맛집러", page.items[0].nickname)
        assertEquals("판다", page.items[1].nickname)
        val next = assertNotNull(page.next)
        assertEquals(20, next.folderId)
    }

    @Test
    fun `다음 쪽이 없으면 next 는 null 이고 목록이 비면 auth 를 부르지 않는다`() {
        val nicknames = FakeNicknames(emptyMap())

        assertNull(PublicListService(FakeLists(listOf(list(1))), nicknames, noReviews).page(PublicListSort.POPULAR, null).next)
        nicknames.calls.clear()
        PublicListService(FakeLists(), nicknames, noReviews).page(PublicListSort.POPULAR, null)

        assertEquals(emptyList(), nicknames.calls)
    }

    @Test
    fun `상세의 mine 은 주인일 때만 true`() {
        val lists = FakeLists()
        lists.detail = PublicListDetail(list(1, owner = 7), places = emptyList<PlaceSummary>(), liked = false)
        val service = PublicListService(lists, FakeNicknames(emptyMap()), noReviews)

        assertEquals(true, service.detail(1, viewerId = 7).mine)
        assertEquals(false, service.detail(1, viewerId = 8).mine)
        assertEquals(false, service.detail(1, viewerId = null).mine)
    }

    @Test
    fun `프로필의 먹 등급은 일기 수가 아니라 다녀온 가게 수로 센다`() {
        val lists = FakeLists(listOf(list(1, 7, likes = 0)), weeklyTop = false)
        val tenDiaries = object : MyReviewPort {
            override fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int) = List(10) {
                MyReviewItem(it.toLong(), 4, emptyList(), Instant.EPOCH, PlaceSummary(1, "a", "CAFE", 37.5, 127.0, 0, null),
                    null, java.time.LocalDate.of(2026, 12, 1))
            }
            override fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace> = error("unused")
            override fun countPlaces(userId: Long) = 2
        }

        val profile = PublicListService(lists, FakeNicknames(emptyMap()), tenDiaries).profile(7)

        assertEquals(TasteLevel.of(2), profile.level)
    }

    @Test
    fun `프로필은 좋아요를 더하고 칭호를 붙인다`() {
        val lists = FakeLists(listOf(list(1, 7, likes = 30), list(2, 7, likes = 20)), weeklyTop = true)
        val reviews = object : MyReviewPort {
            override fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int) = List(5) {
                MyReviewItem(it.toLong(), 4, emptyList(), Instant.EPOCH, PlaceSummary(it.toLong() % 3, "a", "CAFE", 37.5, 127.0, 0, null),
                    null, java.time.LocalDate.of(2026, 12, 1))
            }
            override fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace> = error("unused")
            override fun countPlaces(userId: Long) = 3
        }

        val profile = PublicListService(lists, FakeNicknames(mapOf(7L to "판다")), reviews).profile(7)

        assertEquals("판다", profile.nickname)
        assertEquals(3, profile.level)
        assertEquals(listOf("CAFE"), profile.styleTitles)
        assertEquals(PopularTitle.entries.toList(), profile.popularTitles)
        assertEquals(50, profile.likeCount)
        assertEquals(2, profile.lists.size)
    }

    @Test
    fun `공개 리스트가 없으면 프로필은 없고 닉네임을 묻지 않는다`() {
        val nicknames = FakeNicknames(emptyMap())

        assertFailsWith<ProfileNotFoundException> { PublicListService(FakeLists(), nicknames, noReviews).profile(7) }
        assertEquals(emptyList(), nicknames.calls)
    }
}
