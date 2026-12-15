package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.LocationSearchPort
import com.example.seoul_restaurant_recsys_place.application.service.SearchLocationsService
import com.example.seoul_restaurant_recsys_place.domain.AddressGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaKind
import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import com.example.seoul_restaurant_recsys_place.domain.LocationType
import com.example.seoul_restaurant_recsys_place.domain.PlaceCluster
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SearchLocationsServiceTest {

    private class FakePort(
        val cluster: PlaceCluster = PlaceCluster(0, 0.0, 0.0),
        val areas: List<AreaGroup> = emptyList(),
        val addresses: List<AddressGroup> = emptyList(),
        val places: List<PlaceSummary> = emptyList(),
    ) : LocationSearchPort {
        val calls = mutableListOf<String>()
        var placeLimit: Int? = null

        override fun findStationCluster(text: String): PlaceCluster = cluster.also { calls += "station:$text" }

        override fun findAreaGroups(text: String): List<AreaGroup> = areas.also { calls += "area:$text" }

        override fun findAddressGroups(text: String): List<AddressGroup> = addresses.also { calls += "address:$text" }

        override fun findPlacesByName(text: String, limit: Int): List<PlaceSummary> {
            calls += "place:$text"
            placeLimit = limit
            return places
        }
    }

    private val place = PlaceSummary(1, "강남역 고깃집", "KOREAN", 37.49, 127.02, 3, 4.0, "서울특별시 강남구 강남대로 396")

    @Test
    fun `역으로 끝나면 역을 먼저 찾고 가게를 뒤에 붙인다`() {
        val port = FakePort(cluster = PlaceCluster(212, 37.4986, 127.0281), places = listOf(place))

        val results = SearchLocationsService(port).search(LocationQuery.parse("강남역"))

        assertEquals(listOf(LocationType.STATION, LocationType.PLACE), results.map { it.type })
        assertEquals(listOf("station:강남역", "area:강남역", "place:강남역"), port.calls)
        assertEquals(10, port.placeLimit)
    }

    @Test
    fun `역이 아니고 숫자가 없으면 역과 주소는 찾지 않는다`() {
        val port = FakePort(areas = listOf(AreaGroup(AreaKind.DONG, "강남구 역삼동", 3223, 37.5, 127.03)))

        val results = SearchLocationsService(port).search(LocationQuery.parse("역삼동"))

        assertEquals(listOf("강남구 역삼동"), results.map { it.title })
        assertEquals(listOf("area:역삼동", "place:역삼동"), port.calls)
    }

    @Test
    fun `숫자가 있으면 주소를 찾아 지역 뒤 가게 앞에 놓는다`() {
        val port = FakePort(
            addresses = listOf(AddressGroup("서울특별시 강남구 강남대로 396", 18, 37.498, 127.028)),
            places = listOf(place),
        )

        val results = SearchLocationsService(port).search(LocationQuery.parse("강남대로 396"))

        assertEquals(listOf(LocationType.ADDRESS, LocationType.PLACE), results.map { it.type })
        assertTrue("address:강남대로 396" in port.calls)
    }

    @Test
    fun `가게 5곳 미만인 역은 결과에 없다`() {
        val port = FakePort(cluster = PlaceCluster(4, 37.5, 127.0))

        assertTrue(SearchLocationsService(port).search(LocationQuery.parse("작은역")).isEmpty())
    }
}
