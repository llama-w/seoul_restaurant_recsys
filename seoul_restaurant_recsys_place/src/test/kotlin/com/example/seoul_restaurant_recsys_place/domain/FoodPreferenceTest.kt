package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class FoodPreferenceTest {

    @Test
    fun `최애·싫은 음식 각각 0~3개를 받는다`() {
        assertEquals(FoodPreference(emptyList(), emptyList()), FoodPreference.of(emptyList(), emptyList()))
        val full = FoodPreference.of(listOf("SUSHI", "PIZZA", "BURGER"), listOf("CAFE", "BEER", "PORK"))
        assertEquals(listOf("SUSHI", "PIZZA", "BURGER"), full.likes)
        assertEquals(listOf("CAFE", "BEER", "PORK"), full.dislikes)
    }

    @Test
    fun `4개, 중복, 양쪽 겹침, 모르는 코드는 거절한다`() {
        val invalid = listOf(
            listOf("SUSHI", "PIZZA", "BURGER", "CAFE") to emptyList(),
            emptyList<String>() to listOf("SUSHI", "PIZZA", "BURGER", "CAFE"),
            listOf("SUSHI", "SUSHI") to emptyList(),
            emptyList<String>() to listOf("CAFE", "CAFE"),
            listOf("SUSHI") to listOf("SUSHI"),
            listOf("NOPE") to emptyList(),
            emptyList<String>() to listOf("sushi"),
        )
        for ((likes, dislikes) in invalid) {
            assertFailsWith<InvalidPreferenceException>("$likes / $dislikes") { FoodPreference.of(likes, dislikes) }
        }
    }
}
