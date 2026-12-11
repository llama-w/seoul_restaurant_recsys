package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewTagQueryPort
import com.example.seoul_restaurant_recsys_place.application.service.ReviewTagService
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.ReviewTagCount
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class ReviewTagServiceTest {

    private class FakePort(private val counts: Map<Long, Map<ReviewTag, Int>>) : ReviewTagQueryPort {
        override fun countTags(restaurantId: Long): Map<ReviewTag, Int> =
            counts[restaurantId] ?: throw RestaurantNotFoundException(restaurantId)
    }

    @Test
    fun `가게의 버튼 개수를 많은 순으로 0명은 빼고 돌려준다`() {
        val service = ReviewTagService(FakePort(mapOf(913L to mapOf(ReviewTag.CLEAN to 1, ReviewTag.SOLO to 8, ReviewTag.GROUP to 0))))

        assertEquals(
            listOf(ReviewTagCount(ReviewTag.SOLO, 8), ReviewTagCount(ReviewTag.CLEAN, 1)),
            service.count(913),
        )
    }

    @Test
    fun `가게가 없으면 RestaurantNotFound가 그대로 전파된다`() {
        assertFailsWith<RestaurantNotFoundException> { ReviewTagService(FakePort(emptyMap())).count(1) }
    }
}
