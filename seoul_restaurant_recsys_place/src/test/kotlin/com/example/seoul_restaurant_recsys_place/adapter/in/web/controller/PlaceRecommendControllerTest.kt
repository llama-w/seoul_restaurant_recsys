package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.assertNull

@WebMvcTest(PlaceRecommendController::class)
@Import(PlaceRecommendControllerTest.FakeConfig::class)
class PlaceRecommendControllerTest {

    class FakeUseCase : RecommendPlacesUseCase {
        var lastQuery: RecommendPlacesQuery? = null

        override fun recommend(query: RecommendPlacesQuery): RecommendPlacesResult {
            lastQuery = query
            if (query.category == "NOPE") throw UnknownCategoryException("NOPE")
            return RecommendPlacesResult(
                RankingStrategy.ALS,
                listOf(
                    PlaceSummary(101, "예시식당", "KOREAN", 37.5665, 126.978, 120, 4.35, "서울특별시 중구 세종대로 110"),
                    PlaceSummary(102, "주소없음", "KOREAN", 37.5666, 126.979, 0, null, null),
                ),
            )
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeRecommendUseCase() = FakeUseCase()
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var useCase: FakeUseCase

    private val validBbox = "126.9,37.5,127.1,37.6"

    @BeforeTest
    fun reset() {
        useCase.lastQuery = null
    }

    @Test
    fun `정상 요청이면 200, strategy, items`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox") { header("X-User-Id", "7") }.andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.strategy") { value("als") }
            jsonPath("$.result.items[0].id") { value(101) }
            jsonPath("$.result.items[0].name") { value("예시식당") }
            jsonPath("$.result.items[0].category") { value("KOREAN") }
            jsonPath("$.result.items[0].lat") { value(37.5665) }
            jsonPath("$.result.items[0].lng") { value(126.978) }
            jsonPath("$.result.items[0].reviewCount") { value(120) }
            jsonPath("$.result.items[0].ratingAvg") { value(4.35) }
            jsonPath("$.result.items[0].roadAddress") { value("서울특별시 중구 세종대로 110") }
        }
        assertEquals(RecommendPlacesQuery(BoundingBox(126.9, 37.5, 127.1, 37.6), 50, 7), useCase.lastQuery)
    }

    @Test
    fun `X-User-Id가 없으면 400이 아니라 200이고 userId는 null`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&limit=20").andExpect { status { isOk() } }

        assertNull(useCase.lastQuery!!.userId)
        assertEquals(20, useCase.lastQuery!!.limit)
    }

    @Test
    fun `잘못된 bbox는 400 PLACE_INVALID_BBOX`() {
        listOf("", "?bbox=", "?bbox=abc,1,2,3", "?bbox=127.1,37.5,126.9,37.6").forEach { query ->
            mockMvc.get("/api/v1/places/recommend$query").andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_BBOX") }
            }
        }
    }

    @Test
    fun `잘못된 limit은 400 PLACE_INVALID_LIMIT`() {
        listOf("0", "201", "abc", "-1", "").forEach { limit ->
            mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&limit=$limit").andExpect {
                status { isBadRequest() }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_LIMIT") }
            }
        }
    }

    @Test
    fun `잘못된 X-User-Id는 400 PLACE_INVALID_USER_ID`() {
        listOf("abc", "0", "-3", "1.5", "+5", "05", " 5", "", "9223372036854775808").forEach { value ->
            mockMvc.get("/api/v1/places/recommend?bbox=$validBbox") { header("X-User-Id", value) }.andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_USER_ID") }
            }
        }
    }

    @Test
    fun `검증 순서는 bbox, limit, X-User-Id`() {
        mockMvc.get("/api/v1/places/recommend?bbox=bad&limit=0") { header("X-User-Id", "abc") }.andExpect {
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_BBOX") }
        }
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&limit=0") { header("X-User-Id", "abc") }.andExpect {
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_LIMIT") }
        }
    }

    @Test
    fun `X-Request-Id를 응답 헤더로 돌려준다`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox") { header("X-Request-Id", "r-1") }.andExpect {
            status { isOk() }
            header { string("X-Request-Id", "r-1") }
        }
    }

    @Test
    fun `category를 주면 그대로 유스케이스에 넘기고, 없으면 null`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&category=CAFE") { header("X-User-Id", "7") }
            .andExpect { status { isOk() } }
        assertEquals("CAFE", useCase.lastQuery!!.category)

        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox").andExpect { status { isOk() } }
        assertNull(useCase.lastQuery!!.category)
    }

    @Test
    fun `없는 category는 400 PLACE_INVALID_CATEGORY`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&category=NOPE").andExpect {
            status { isBadRequest() }
            jsonPath("$.code") { value(400) }
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_CATEGORY") }
        }
    }

    @Test
    fun `X-User-Id 오류가 category 오류보다 먼저다`() {
        mockMvc.get("/api/v1/places/recommend?bbox=$validBbox&category=NOPE") { header("X-User-Id", "abc") }.andExpect {
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_USER_ID") }
        }
        assertNull(useCase.lastQuery)
    }

    @Test
    fun `roadAddress가 없는 항목도 키를 null로 내려준다`() {
        val body = mockMvc.get("/api/v1/places/recommend?bbox=$validBbox").andReturn().response.contentAsString

        assertTrue(body.contains("\"roadAddress\":null"), body)
    }
}
