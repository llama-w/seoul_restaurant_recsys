package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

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
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals

@WebMvcTest(PlaceController::class)
@Import(PlaceControllerTest.FakeConfig::class)
class PlaceControllerTest {

    class FakeUseCase : SearchPlacesUseCase {
        var lastQuery: SearchPlacesQuery? = null

        override fun search(query: SearchPlacesQuery): List<PlaceSummary> {
            lastQuery = query
            if (query.category == "NOPE") throw UnknownCategoryException("NOPE")
            return listOf(PlaceSummary(101, "예시식당", "KOREAN", 37.5665, 126.978, 120, 4.35))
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
            jsonPath("$.items[0].id") { value(101) }
            jsonPath("$.items[0].name") { value("예시식당") }
            jsonPath("$.items[0].category") { value("KOREAN") }
            jsonPath("$.items[0].lat") { value(37.5665) }
            jsonPath("$.items[0].lng") { value(126.978) }
            jsonPath("$.items[0].reviewCount") { value(120) }
            jsonPath("$.items[0].ratingAvg") { value(4.35) }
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
                jsonPath("$.code") { value("PLACE_INVALID_BBOX") }
            }
        }
    }

    @Test
    fun `잘못된 limit은 400 PLACE_INVALID_LIMIT`() {
        listOf("0", "201", "abc", "-1", "").forEach { limit ->
            mockMvc.get("/api/v1/places?bbox=$validBbox&limit=$limit").andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value("PLACE_INVALID_LIMIT") }
            }
        }
    }

    @Test
    fun `없는 category는 400 PLACE_INVALID_CATEGORY`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox&category=NOPE").andExpect {
            status { isBadRequest() }
            jsonPath("$.code") { value("PLACE_INVALID_CATEGORY") }
        }
    }

    @Test
    fun `오류 응답은 code message requestId를 가지며 X-Request-Id를 그대로 돌려준다`() {
        mockMvc.get("/api/v1/places") { header("X-Request-Id", "req-123") }.andExpect {
            status { isBadRequest() }
            jsonPath("$.code") { exists() }
            jsonPath("$.message") { exists() }
            jsonPath("$.requestId") { value("req-123") }
            header { string("X-Request-Id", "req-123") }
        }
    }

    @Test
    fun `X-Request-Id가 없으면 생성해서 오류 응답과 헤더에 넣는다`() {
        val result = mockMvc.get("/api/v1/places").andReturn()

        val header = result.response.getHeader("X-Request-Id")
        assert(!header.isNullOrBlank())
        assert(result.response.contentAsString.contains("\"requestId\":\"$header\""))
    }

    @Test
    fun `인증 헤더 없이도 조회할 수 있다`() {
        mockMvc.get("/api/v1/places?bbox=$validBbox").andExpect { status { isOk() } }
    }
}
