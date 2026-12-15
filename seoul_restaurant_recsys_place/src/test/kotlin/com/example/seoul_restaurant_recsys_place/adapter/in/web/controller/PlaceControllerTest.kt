package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@WebMvcTest(PlaceController::class)
@Import(PlaceControllerTest.FakeConfig::class)
class PlaceControllerTest {

    class FakeUseCase : SearchPlacesUseCase {
        var lastQuery: SearchPlacesQuery? = null

        override fun search(query: SearchPlacesQuery): List<PlaceSummary> {
            lastQuery = query
            if (query.category == "NOPE") throw UnknownCategoryException("NOPE")
            if (query.category == "BOOM") throw IllegalStateException("secret internal detail")
            return listOf(
                    PlaceSummary(101, "예시식당", "KOREAN", 37.5665, 126.978, 120, 4.35, "서울특별시 중구 세종대로 110"),
                    PlaceSummary(102, "주소없음", "KOREAN", 37.5666, 126.979, 0, null, null),
                )
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeUseCase() = FakeUseCase()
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
    fun `유효한 요청이면 200과 items를 반환한다`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox").andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.items[0].id") { value(101) }
            jsonPath("$.result.items[0].name") { value("예시식당") }
            jsonPath("$.result.items[0].category") { value("KOREAN") }
            jsonPath("$.result.items[0].lat") { value(37.5665) }
            jsonPath("$.result.items[0].lng") { value(126.978) }
            jsonPath("$.result.items[0].reviewCount") { value(120) }
            jsonPath("$.result.items[0].ratingAvg") { value(4.35) }
            jsonPath("$.result.items[0].roadAddress") { value("서울특별시 중구 세종대로 110") }
        }
    }

    @Test
    fun `bbox와 category와 limit을 유스케이스에 전달한다`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox&category=CAFE&limit=20").andExpect { status { isOk() } }

        assertEquals(SearchPlacesQuery(BoundingBox(126.9, 37.5, 127.1, 37.6), "CAFE", 20), useCase.lastQuery)
    }

    @Test
    fun `category와 limit을 생략하면 기본값으로 전달한다`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox").andExpect { status { isOk() } }

        assertEquals(SearchPlacesQuery(BoundingBox(126.9, 37.5, 127.1, 37.6), null, 50), useCase.lastQuery)
    }

    @Test
    fun `잘못된 bbox는 400 PLACE_INVALID_BBOX`() {
        listOf(
            "",
            "?bbox=",
            "?bbox=abc,1,2,3",
            "?bbox=126.9,37.5,127.1",
            "?bbox=126.9,37.5,127.1,37.6,1",
            "?bbox=-181,37.5,127.1,37.6",
            "?bbox=126.9,37.5,127.1,91",
            "?bbox=127.1,37.5,126.9,37.6",
            "?bbox=126.9,37.6,127.1,37.5",
        ).forEach { query ->
            mockMvc.get("/api/v1/places$query").andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_BBOX") }
            }
        }
    }

    @Test
    fun `잘못된 limit은 400 PLACE_INVALID_LIMIT`() {
        listOf("0", "201", "abc", "-1", "").forEach { limit ->
            mockMvc.get("/api/v1/places?bbox=$validBbox&limit=$limit").andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_LIMIT") }
            }
        }
    }

    @Test
    fun `없는 category는 400 PLACE_INVALID_CATEGORY`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox&category=NOPE").andExpect {
            status { isBadRequest() }
            jsonPath("$.code") { value(400) }
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_CATEGORY") }
        }
    }

    @Test
    fun `X-Request-Id를 응답 헤더로 그대로 돌려주고 본문에는 넣지 않는다`() {
        mockMvc.get("/api/v1/places") { header("X-Request-Id", "req-123") }.andExpect {
            status { isBadRequest() }
            header { string("X-Request-Id", "req-123") }
            jsonPath("$.result.message") { exists() }
            jsonPath("$.requestId") { doesNotExist() }
            jsonPath("$.result.requestId") { doesNotExist() }
        }
    }

    @Test
    fun `X-Request-Id가 없으면 생성해서 응답 헤더에 넣는다`() {
        val header = mockMvc.get("/api/v1/places").andReturn().response.getHeader("X-Request-Id")

        assert(!header.isNullOrBlank())
    }

    @Test
    fun `예상하지 못한 예외는 500 PLACE_INTERNAL_ERROR이고 내부 정보를 노출하지 않는다`() {
        val response = mockMvc.get("/api/v1/places?bbox=$validBbox&category=BOOM").andExpect {
            status { isInternalServerError() }
            jsonPath("$.code") { value(500) }
            jsonPath("$.result.errorCode") { value("PLACE_INTERNAL_ERROR") }
        }.andReturn().response.contentAsString

        assert("secret" !in response)
        assert("IllegalStateException" !in response)
        assert("trace" !in response)
    }

    @Test
    fun `없는 경로는 404 PLACE_NOT_FOUND`() {
        mockMvc.get("/api/v1/nothing").andExpect {
            status { isNotFound() }
            jsonPath("$.code") { value(404) }
            jsonPath("$.result.errorCode") { value("PLACE_NOT_FOUND") }
        }
    }

    @Test
    fun `허용되지 않는 메서드는 405 PLACE_METHOD_NOT_ALLOWED`() {
        mockMvc.post("/api/v1/places?bbox=$validBbox").andExpect {
            status { isMethodNotAllowed() }
            jsonPath("$.code") { value(405) }
            jsonPath("$.result.errorCode") { value("PLACE_METHOD_NOT_ALLOWED") }
        }
    }

    @Test
    fun `모든 응답에서 본문 code는 HTTP 상태코드와 같다`() {
        listOf(
            "/api/v1/places?bbox=$validBbox",
            "/api/v1/places",
            "/api/v1/places?bbox=$validBbox&limit=0",
            "/api/v1/places?bbox=$validBbox&category=NOPE",
            "/api/v1/places?bbox=$validBbox&category=BOOM",
            "/api/v1/nothing",
        ).forEach { path ->
            val response = mockMvc.get(path).andReturn().response
            val code = com.fasterxml.jackson.databind.ObjectMapper().readTree(response.contentAsString).get("code").asInt()
            assertEquals(response.status, code, path)
        }
    }

    @Test
    fun `인증 헤더 없이도 조회할 수 있다`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox").andExpect { status { isOk() } }
    }

    @Test
    fun `roadAddress가 없는 항목도 키를 null로 내려준다`() {
        val body = mockMvc.get("/api/v1/places?bbox=$validBbox").andReturn().response.contentAsString

        assertTrue(body.contains("\"roadAddress\":null"), body)
    }
}
