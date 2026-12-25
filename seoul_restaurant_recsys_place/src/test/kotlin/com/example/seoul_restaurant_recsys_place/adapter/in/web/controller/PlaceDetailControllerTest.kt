package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetPlaceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.Menu
import com.example.seoul_restaurant_recsys_place.domain.MenuSource
import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import kotlin.test.Test

@WebMvcTest(controllers = [PlaceDetailController::class])
@Import(PlaceDetailControllerTest.FakeConfig::class)
class PlaceDetailControllerTest {

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeGetPlace() = object : GetPlaceUseCase {
            private fun place(id: Long) = PlaceSummary(id, "통영굴밥", "KOREAN", 37.57, 126.98, 3, 4.5, "서울특별시 종로구 종로 1")

            override fun get(restaurantId: Long): PlaceDetail = when (restaurantId) {
                913L -> PlaceDetail(place(913), listOf(Menu("굴밥", 9000), Menu("굴전", null)), MenuSource.SEOUL_TOURISM_2022)
                914L -> PlaceDetail(place(914), emptyList(), null)
                else -> throw RestaurantNotFoundException(restaurantId)
            }
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Test
    fun `로그인 없이 200과 가게, 메뉴, 출처와 기준 연도`() {
        mockMvc.get("/api/v1/places/913").andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.place.id") { value(913) }
            jsonPath("$.result.place.name") { value("통영굴밥") }
            jsonPath("$.result.place.roadAddress") { value("서울특별시 종로구 종로 1") }
            jsonPath("$.result.menus.items.length()") { value(2) }
            jsonPath("$.result.menus.items[0].name") { value("굴밥") }
            jsonPath("$.result.menus.items[0].price") { value(9000) }
            jsonPath("$.result.menus.items[1].price") { value(null) }
            jsonPath("$.result.menus.source") { value("서울관광재단") }
            jsonPath("$.result.menus.asOf") { value("2022") }
        }
    }

    @Test
    fun `메뉴가 없으면 빈 items와 null source, asOf`() {
        mockMvc.get("/api/v1/places/914").andExpect {
            status { isOk() }
            jsonPath("$.result.menus.items.length()") { value(0) }
            jsonPath("$.result.menus.source") { value(null) }
            jsonPath("$.result.menus.asOf") { value(null) }
        }
    }

    @Test
    fun `가게가 없으면 404 PLACE_RESTAURANT_NOT_FOUND`() {
        mockMvc.get("/api/v1/places/999").andExpect {
            status { isNotFound() }
            jsonPath("$.result.errorCode") { value("PLACE_RESTAURANT_NOT_FOUND") }
        }
    }

    @Test
    fun `경로 id가 양의 정수가 아니면 400 PLACE_INVALID_RESTAURANT_ID`() {
        listOf("abc", "0", "-1").forEach { id ->
            mockMvc.get("/api/v1/places/$id").andExpect {
                status { isBadRequest() }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_RESTAURANT_ID") }
            }
        }
    }
}
