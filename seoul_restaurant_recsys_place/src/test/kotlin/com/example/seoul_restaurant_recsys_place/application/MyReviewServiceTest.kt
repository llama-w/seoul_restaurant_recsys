package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.application.service.MyReviewService
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class MyReviewServiceTest {

    private fun item(id: Long, day: Int) = MyReviewItem(
        reviewId = id, rating = 4, tags = emptyList(), createdAt = Instant.EPOCH,
        place = PlaceSummary(1, "가게", "KOREAN", 37.5, 127.0, 3, 4.0),
        content = null, visitedOn = LocalDate.of(2026, 12, day),
    )

    private class FakePort(private val all: List<MyReviewItem>) : MyReviewPort {
        var asked: Triple<Long, ReviewCursor?, Int>? = null
        var askedPlace: Long? = null
        var askedVisited: Pair<Long, Int>? = null
        override fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int): List<MyReviewItem> {
            asked = Triple(userId, cursor, limit)
            askedPlace = restaurantId
            return all.take(limit)
        }
        override fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace> {
            askedVisited = userId to limit
            return emptyList()
        }
        override fun countPlaces(userId: Long) = 0
    }

    @Test
    fun `21편이면 20편과 마지막 항목의 커서를 주고 21번째는 다음 쪽이다`() {
        val port = FakePort((1..21).map { item(100L - it, 28 - it) })

        val page = MyReviewService(port).list(7, null, null)

        assertEquals(20, page.items.size)
        assertEquals(ReviewCursor(page.items.last().visitedOn, page.items.last().reviewId), page.nextCursor)
        assertEquals(Triple(7L, null, 21), port.asked)
    }

    @Test
    fun `20편 이하면 다음 커서가 없고 받은 커서를 port에 넘긴다`() {
        val port = FakePort((1..20).map { item(it.toLong(), 1) })
        val cursor = ReviewCursor(LocalDate.of(2026, 12, 1), 50)

        val page = MyReviewService(port).list(7, 3, cursor)

        assertEquals(20, page.items.size)
        assertNull(page.nextCursor)
        assertEquals(cursor, port.asked!!.second)
        assertEquals(3L, port.askedPlace)
    }

    @Test
    fun `visitedPlaces는 MAX 1000으로 포트를 부른다`() {
        val port = FakePort(emptyList())

        MyReviewService(port).visitedPlaces(7)

        assertEquals(7L to 1000, port.askedVisited)
    }
}
