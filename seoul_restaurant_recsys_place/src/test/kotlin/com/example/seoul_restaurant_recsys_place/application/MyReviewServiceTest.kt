package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.application.service.MyReviewService
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals

class MyReviewServiceTest {

    private val review = MyReviewItem(
        reviewId = 12,
        rating = 4,
        tags = listOf(ReviewTag.SOLO),
        createdAt = Instant.parse("2026-12-18T10:20:30Z"),
        place = PlaceSummary(1, "가게", "KOREAN", 37.5, 127.0, 3, 4.0),
    )

    private class FakePort(private val reviews: List<MyReviewItem>) : MyReviewPort {
        var askedUser: Long? = null
        var askedLimit: Int? = null

        override fun findMine(userId: Long, limit: Int): List<MyReviewItem> {
            askedUser = userId
            askedLimit = limit
            return reviews
        }
    }

    @Test
    fun `내 리뷰를 최대 100개까지 port에서 받아 그대로 돌려준다`() {
        val port = FakePort(listOf(review))

        val result = MyReviewService(port).list(7)

        assertEquals(listOf(review), result)
        assertEquals(7L, port.askedUser)
        assertEquals(100, port.askedLimit)
    }
}
