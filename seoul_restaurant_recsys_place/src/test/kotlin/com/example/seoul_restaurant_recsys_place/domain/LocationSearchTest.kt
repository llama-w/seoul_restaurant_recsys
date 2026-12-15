package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LocationQueryTest {

    @Test
    fun `앞뒤 공백을 지우고 연속 공백은 하나로 줄인다`() {
        assertEquals("강남구 역삼동", LocationQuery.parse("  강남구 \t  역삼동 ").text)
    }

    @Test
    fun `q 없음 빈 값 1자 51자는 거부한다`() {
        listOf(null, "", "   ", "가", "가".repeat(51)).forEach {
            assertFailsWith<InvalidLocationQueryException> { LocationQuery.parse(it) }
        }
    }

    @Test
    fun `2자와 50자는 받는다`() {
        assertEquals("역삼", LocationQuery.parse("역삼").text)
        assertEquals(50, LocationQuery.parse("가".repeat(50)).text.length)
    }

    @Test
    fun `이모지는 글자 하나로 센다`() {
        assertEquals("🍜🍜", LocationQuery.parse("🍜🍜").text)
        assertFailsWith<InvalidLocationQueryException> { LocationQuery.parse("🍜") }
    }

    @Test
    fun `역으로 끝나면 역 검색 대상이다`() {
        assertTrue(LocationQuery.parse("강남역").isStation)
        assertFalse(LocationQuery.parse("역삼동").isStation)
    }

    @Test
    fun `숫자가 있으면 주소 검색 대상이다`() {
        assertTrue(LocationQuery.parse("강남대로 396").isAddress)
        assertFalse(LocationQuery.parse("을지로").isAddress)
    }
}

class LocationSearchRulesTest {

    private fun area(kind: AreaKind, title: String, count: Int) = AreaGroup(kind, title, count, 37.5, 127.0)

    private fun place(id: Long, name: String) = PlaceSummary(id, name, "KOREAN", 37.5, 127.0, 0, null, "서울특별시 중구 $name 1")

    @Test
    fun `이름이 든 가게가 5곳 이상이면 역 결과 하나를 만든다`() {
        val station = stationResult("강남역", PlaceCluster(5, 37.4986, 127.0281))!!

        assertEquals(LocationType.STATION, station.type)
        assertEquals("강남역", station.title)
        assertEquals("근처", station.subtitle)
        assertEquals(37.4986, station.lat)
        assertEquals(127.0281, station.lng)
        assertNull(station.place)
    }

    @Test
    fun `가게가 5곳 미만이면 역 결과가 없다`() {
        assertNull(stationResult("작은역", PlaceCluster(4, 37.5, 127.0)))
    }

    @Test
    fun `이름이 든 가게의 절반 이상이 중앙값 2km 안에 없으면 역 결과가 없다`() {
        assertNull(stationResult("신촌역", PlaceCluster(10, 37.5, 127.0, nearby = 4)))
    }

    @Test
    fun `중앙값 2km 안에 절반이 모여 있으면 역 결과를 낸다`() {
        val station = stationResult("수원역", PlaceCluster(10, 37.266, 127.0, nearby = 5))

        assertEquals("수원역", station?.title)
    }

    @Test
    fun `시 이름과 같으면 그 시를 동 도로명보다 먼저 낸다`() {
        val groups = listOf(
            area(AreaKind.DONG, "수원시 팔달구 매산로1가", 900),
            area(AreaKind.SI, "수원시", 15792),
        )

        assertEquals(listOf("수원시"), areaResults(groups).map { it.title })
    }

    @Test
    fun `같은 이름의 구가 여러 지역에 있으면 모두 가게 많은 순으로 낸다`() {
        val groups = listOf(
            area(AreaKind.GU, "인천 중구", 2000),
            area(AreaKind.DONG, "중구 을지로3가", 229),
            area(AreaKind.GU, "중구", 6000),
        )

        assertEquals(listOf("중구", "인천 중구"), areaResults(groups).map { it.title })
    }

    @Test
    fun `구 이름과 같으면 구 1개만 낸다`() {
        val groups = listOf(
            area(AreaKind.DONG, "마포구 서교동", 1916),
            area(AreaKind.GU, "마포구", 9132),
            area(AreaKind.DONG, "마포구 연남동", 918),
        )

        assertEquals(listOf("마포구"), areaResults(groups).map { it.title })
    }

    @Test
    fun `동과 도로명 묶음은 가게 많은 순 최대 4개`() {
        val groups = listOf(
            area(AreaKind.DONG, "중구 을지로3가", 229),
            area(AreaKind.ROAD, "중구 을지로", 314),
            area(AreaKind.DONG, "중구 을지로2가", 211),
            area(AreaKind.DONG, "중구 을지로4가", 64),
            area(AreaKind.DONG, "중구 을지로6가", 168),
        )

        val results = areaResults(groups)

        assertEquals(listOf("중구 을지로", "중구 을지로3가", "중구 을지로2가", "중구 을지로6가"), results.map { it.title })
        assertTrue(results.all { it.type == LocationType.AREA && it.subtitle == null && it.place == null })
    }

    @Test
    fun `가게 수가 같으면 이름순`() {
        val groups = listOf(area(AreaKind.ROAD, "중구 나길", 3), area(AreaKind.DONG, "중구 가동", 3))

        assertEquals(listOf("중구 가동", "중구 나길"), areaResults(groups).map { it.title })
    }

    @Test
    fun `주소 결과는 주소를 제목으로 최대 4개`() {
        val addresses = (1..5).map { AddressGroup("서울특별시 강남구 강남대로 39$it", 6 - it, 37.49, 127.02) }

        val results = addressResults(addresses)

        assertEquals(4, results.size)
        assertEquals("서울특별시 강남구 강남대로 391", results.first().title)
        assertTrue(results.all { it.type == LocationType.ADDRESS && it.subtitle == null && it.place == null })
    }

    @Test
    fun `가게 결과는 주소를 부제로 가게 값을 함께 싣는다`() {
        val p = place(7, "명동교자")

        val result = placeResults(listOf(p)).single()

        assertEquals(LocationType.PLACE, result.type)
        assertEquals("명동교자", result.title)
        assertEquals("서울특별시 중구 명동교자 1", result.subtitle)
        assertEquals(p, result.place)
    }

    @Test
    fun `역 지역 주소 가게 순으로 합치고 최대 10개`() {
        val station = stationResult("을지로입구역", PlaceCluster(9, 37.56, 126.98))
        val areas = areaResults(listOf(area(AreaKind.DONG, "중구 을지로1가", 10)))
        val addresses = addressResults(listOf(AddressGroup("서울특별시 중구 을지로 1", 1, 37.5, 126.9)))
        val places = placeResults((1L..10L).map { place(it, "가게$it") })

        val merged = mergeLocationResults(station, areas, addresses, places)

        assertEquals(10, merged.size)
        assertEquals(
            listOf(LocationType.STATION, LocationType.AREA, LocationType.ADDRESS) + List(7) { LocationType.PLACE },
            merged.map { it.type },
        )
        assertEquals("가게1", merged[3].title)
    }

    @Test
    fun `아무것도 없으면 빈 목록`() {
        assertTrue(mergeLocationResults(null, emptyList(), emptyList(), emptyList()).isEmpty())
    }
}
