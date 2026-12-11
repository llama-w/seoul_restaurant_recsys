package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.`in`.InvalidLimitException
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.UnknownCategoryException
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.service.SearchPlacesService
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SearchPlacesServiceTest {

    private val bbox = BoundingBox(126.9, 37.5, 127.1, 37.6)

    private val place = PlaceSummary(
        id = 1,
        name = "예시식당",
        category = "KOREAN",
        lat = 37.55,
        lng = 127.0,
        reviewCount = 10,
        ratingAvg = 4.5,
    )

    private class FakePlaceQueryPort(
        private val categories: Set<String>,
        private val result: List<PlaceSummary>,
    ) : PlaceQueryPort {
        var lastBbox: BoundingBox? = null
        var lastCategory: String? = null
        var lastLimit: Int? = null
        var searchCalls = 0

        override fun categoryExists(code: String) = code in categories

        override fun findActiveInBbox(
            bbox: BoundingBox,
            categoryCode: String?,
            limit: Int,
            excludedRawCategories: Set<String>,
            onlyRawCategories: Set<String>?,
            nearCenterFirst: Boolean,
            spreadOverGrid: Boolean,
        ): List<PlaceSummary> {
            searchCalls++
            lastBbox = bbox
            lastCategory = categoryCode
            lastLimit = limit
            return result
        }
    }

    @Test
    fun `조회 조건을 포트에 그대로 전달하고 결과를 반환한다`() {
        val port = FakePlaceQueryPort(setOf("KOREAN"), listOf(place))
        val service = SearchPlacesService(port)

        val result = service.search(SearchPlacesQuery(bbox, "KOREAN", 20))

        assertEquals(listOf(place), result)
        assertEquals(bbox, port.lastBbox)
        assertEquals("KOREAN", port.lastCategory)
        assertEquals(20, port.lastLimit)
    }

    @Test
    fun `category와 limit을 생략하면 category 없이 기본 50개로 조회한다`() {
        val port = FakePlaceQueryPort(emptySet(), emptyList())
        val service = SearchPlacesService(port)

        val result = service.search(SearchPlacesQuery(bbox))

        assertTrue(result.isEmpty())
        assertNull(port.lastCategory)
        assertEquals(50, port.lastLimit)
    }

    @Test
    fun `존재하지 않는 category면 조회하지 않고 실패한다`() {
        val port = FakePlaceQueryPort(setOf("KOREAN"), listOf(place))
        val service = SearchPlacesService(port)

        assertFailsWith<UnknownCategoryException> { service.search(SearchPlacesQuery(bbox, "NOPE")) }
        assertEquals(0, port.searchCalls)
    }

    @Test
    fun `limit은 1에서 200 사이여야 한다`() {
        assertFailsWith<InvalidLimitException> { SearchPlacesQuery(bbox, limit = 0) }
        assertFailsWith<InvalidLimitException> { SearchPlacesQuery(bbox, limit = 201) }
        SearchPlacesQuery(bbox, limit = 1)
        SearchPlacesQuery(bbox, limit = 200)
    }
}
