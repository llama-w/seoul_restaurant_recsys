package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.PreferenceView
import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.application.port.out.StoredTaste
import com.example.seoul_restaurant_recsys_place.application.port.out.TasteSignals
import com.example.seoul_restaurant_recsys_place.application.service.FoodPreferenceService
import com.example.seoul_restaurant_recsys_place.domain.FoodPreference
import com.example.seoul_restaurant_recsys_place.domain.InvalidPreferenceException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class FoodPreferenceServiceTest {

    private class FakePort : FoodPreferencePort {
        val saved = mutableMapOf<Long, FoodPreference>()
        override fun find(userId: Long) = saved[userId]
        override fun save(userId: Long, preference: FoodPreference) {
            saved[userId] = preference
        }
        override fun findWithReviewCount(userId: Long, reviewCountUpTo: Int) = StoredTaste(saved[userId], 0)
        override fun findTasteSignals(userId: Long) = TasteSignals(saved[userId], emptyList())
    }

    @Test
    fun `저장한 적 없으면 onboarded=false와 빈 목록`() {
        assertEquals(PreferenceView(false, emptyList(), emptyList()), FoodPreferenceService(FakePort()).get(7))
    }

    @Test
    fun `전체 교체로 저장하고 onboarded=true, 다른 유저는 그대로`() {
        val port = FakePort()
        val service = FoodPreferenceService(port)
        service.replace(8, listOf("PIZZA"), emptyList())

        service.replace(7, listOf("SUSHI"), listOf("CAFE"))
        val replaced = service.replace(7, emptyList(), emptyList())

        assertEquals(PreferenceView(true, emptyList(), emptyList()), replaced)
        assertEquals(replaced, service.get(7))
        assertEquals(PreferenceView(true, listOf("PIZZA"), emptyList()), service.get(8))
    }

    @Test
    fun `규칙에 어긋나면 저장하지 않는다`() {
        val port = FakePort()
        val service = FoodPreferenceService(port)
        service.replace(7, listOf("SUSHI"), emptyList())

        assertFailsWith<InvalidPreferenceException> { service.replace(7, listOf("SUSHI", "PIZZA", "BURGER", "CAFE"), emptyList()) }
        assertFailsWith<InvalidPreferenceException> { service.replace(7, listOf("CAFE"), listOf("CAFE")) }

        assertEquals(listOf("SUSHI"), service.get(7).likes)
    }
}
