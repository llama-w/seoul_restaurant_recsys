package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.ReviewTagUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.ReviewTagCount
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import kotlin.test.Test

@WebMvcTest(controllers = [ReviewTagController::class])
@Import(ReviewTagControllerTest.FakeConfig::class)
class ReviewTagControllerTest {

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeReviewTags() = object : ReviewTagUseCase {
            override fun count(restaurantId: Long): List<ReviewTagCount> = when (restaurantId) {
                913L -> listOf(ReviewTagCount(ReviewTag.SOLO, 8), ReviewTagCount(ReviewTag.CLEAN, 1))
                914L -> emptyList()
                else -> throw RestaurantNotFoundException(restaurantId)
            }
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Test
    fun `로그인 없이 200과 items(tag, count)`() {
        mockMvc.get("/api/v1/places/913/review-tags").andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.items.length()") { value(2) }
            jsonPath("$.result.items[0].tag") { value("SOLO") }
            jsonPath("$.result.items[0].count") { value(8) }
            jsonPath("$.result.items[1].tag") { value("CLEAN") }
            jsonPath("$.result.items[1].count") { value(1) }
        }
    }

    @Test
    fun `기록이 없으면 빈 items`() {
        mockMvc.get("/api/v1/places/914/review-tags").andExpect {
            status { isOk() }
            jsonPath("$.result.items.length()") { value(0) }
        }
    }

    @Test
    fun `가게가 없으면 404 PLACE_RESTAURANT_NOT_FOUND`() {
        mockMvc.get("/api/v1/places/999/review-tags").andExpect {
            status { isNotFound() }
            jsonPath("$.result.errorCode") { value("PLACE_RESTAURANT_NOT_FOUND") }
        }
    }

    @Test
    fun `경로 id가 양의 정수가 아니면 400 PLACE_INVALID_RESTAURANT_ID`() {
        listOf("abc", "0", "-1").forEach { id ->
            mockMvc.get("/api/v1/places/$id/review-tags").andExpect {
                status { isBadRequest() }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_RESTAURANT_ID") }
            }
        }
    }
}
