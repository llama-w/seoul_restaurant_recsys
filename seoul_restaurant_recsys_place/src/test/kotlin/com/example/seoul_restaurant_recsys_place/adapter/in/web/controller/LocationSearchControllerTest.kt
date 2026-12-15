package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchLocationsUseCase
import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import com.example.seoul_restaurant_recsys_place.domain.LocationResult
import com.example.seoul_restaurant_recsys_place.domain.LocationType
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
import kotlin.test.assertNull

@WebMvcTest(LocationSearchController::class)
@Import(LocationSearchControllerTest.FakeConfig::class)
class LocationSearchControllerTest {

    class FakeUseCase : SearchLocationsUseCase {
        var lastQuery: LocationQuery? = null

        override fun search(query: LocationQuery): List<LocationResult> {
            lastQuery = query
            if (query.text == "없음") return emptyList()
            val place = PlaceSummary(7, "강남역 국밥", "KOREAN", 37.498, 127.028, 12, 4.5, "서울특별시 강남구 강남대로 396")
            return listOf(
                LocationResult(LocationType.STATION, "강남역", "근처", 37.4986, 127.0281),
                LocationResult(LocationType.PLACE, place.name, place.roadAddress, place.lat, place.lng, place),
            )
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeLocationSearch() = FakeUseCase()
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var useCase: FakeUseCase

    @BeforeTest
    fun reset() {
        useCase.lastQuery = null
    }

    @Test
    fun `결과를 type title subtitle lat lng place로 내려준다`() {
        mockMvc.get("/api/v1/places/search") { param("q", "강남역") }.andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.items[0].type") { value("STATION") }
            jsonPath("$.result.items[0].title") { value("강남역") }
            jsonPath("$.result.items[0].subtitle") { value("근처") }
            jsonPath("$.result.items[0].lat") { value(37.4986) }
            jsonPath("$.result.items[0].lng") { value(127.0281) }
            jsonPath("$.result.items[0].place") { value(null as Any?) }
            jsonPath("$.result.items[1].type") { value("PLACE") }
            jsonPath("$.result.items[1].place.id") { value(7) }
            jsonPath("$.result.items[1].place.name") { value("강남역 국밥") }
            jsonPath("$.result.items[1].place.category") { value("KOREAN") }
            jsonPath("$.result.items[1].place.reviewCount") { value(12) }
            jsonPath("$.result.items[1].place.ratingAvg") { value(4.5) }
            jsonPath("$.result.items[1].place.roadAddress") { value("서울특별시 강남구 강남대로 396") }
        }
    }

    @Test
    fun `검색어를 정규화해 유스케이스에 넘긴다`() {
        mockMvc.get("/api/v1/places/search") { param("q", "  강남구   역삼동 ") }.andExpect { status { isOk() } }

        assertEquals("강남구 역삼동", useCase.lastQuery?.text)
    }

    @Test
    fun `결과가 없으면 200과 빈 목록`() {
        mockMvc.get("/api/v1/places/search") { param("q", "없음") }.andExpect {
            status { isOk() }
            jsonPath("$.result.items.length()") { value(0) }
        }
    }

    @Test
    fun `q 없음 빈 값 1자 51자는 400 PLACE_INVALID_QUERY`() {
        val cases: List<String?> = listOf(null, "", " ", "가", "가".repeat(51))
        cases.forEach { q ->
            mockMvc.get("/api/v1/places/search") { q?.let { param("q", it) } }.andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_QUERY") }
            }
        }
        assertNull(useCase.lastQuery)
    }

    @Test
    fun `특수문자와 이모지 검색어도 오류 없이 처리한다`() {
        listOf("%%", "'; drop", "🍜🍜").forEach { q ->
            mockMvc.get("/api/v1/places/search") { param("q", q) }.andExpect { status { isOk() } }
            assertEquals(q, useCase.lastQuery?.text)
        }
    }
}
