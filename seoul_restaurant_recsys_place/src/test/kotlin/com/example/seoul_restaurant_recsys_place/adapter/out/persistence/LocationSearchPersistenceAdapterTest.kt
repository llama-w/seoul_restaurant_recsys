package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.domain.AreaKind
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@SpringBootTest
@Import(TestcontainersConfig::class)
class LocationSearchPersistenceAdapterTest {

    @Autowired
    lateinit var adapter: LocationSearchPersistenceAdapter

    @Autowired
    lateinit var jdbc: JdbcClient

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
    }

    private var seq = 0

    private fun insert(
        name: String,
        road: String = "서울특별시 중구 세종대로 110",
        jibun: String = "서울특별시 중구 태평로1가 31",
        lat: Double = 37.5665,
        lng: Double = 126.978,
        active: Boolean = true,
        reviewCount: Int? = null,
    ): Long {
        val id = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active, road_address, jibun_address)
            VALUES ('test', :sourceId, :name, 'KOREAN', ST_SetSRID(ST_MakePoint(:lng, :lat), 4326), :active, :road, :jibun)
            RETURNING id
            """.trimIndent()
        )
            .param("sourceId", "s${seq++}")
            .param("name", name)
            .param("lng", lng)
            .param("lat", lat)
            .param("active", active)
            .param("road", road)
            .param("jibun", jibun)
            .query(Long::class.java)
            .single()
        if (reviewCount != null) {
            jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count) VALUES (:id, :count)")
                .param("id", id)
                .param("count", reviewCount)
                .update()
        }
        return id
    }

    @Test
    fun `Flyway가 pg_trgm과 이름 도로명 지번 GIN 인덱스를 만든다`() {
        val indexes = jdbc.sql("SELECT indexname FROM pg_indexes WHERE tablename = 'restaurant'")
            .query(String::class.java).list()

        assertTrue(indexes.containsAll(listOf("idx_restaurant_name_trgm", "idx_restaurant_road_address_trgm", "idx_restaurant_jibun_address_trgm")))
    }

    @Test
    fun `역 이름이 든 가게 수와 좌표 중앙값`() {
        insert("강남역 A", lat = 37.1, lng = 127.1)
        insert("강남역 B", lat = 37.2, lng = 127.3)
        insert("강남역 C", lat = 37.9, lng = 127.2)
        insert("강남역 닫음", active = false)
        insert("역삼 D")

        val cluster = adapter.findStationCluster("강남역")

        assertEquals(3, cluster.count)
        assertEquals(37.2, cluster.lat, 1e-9)
        assertEquals(127.2, cluster.lng, 1e-9)
    }

    @Test
    fun `동과 도로명이 검색어로 시작하면 구 단위로 묶는다`() {
        insert("a", road = "서울특별시 중구 을지로 1", jibun = "서울특별시 중구 을지로3가 1")
        insert("b", road = "서울특별시 중구 을지로 2", jibun = "서울특별시 중구 을지로3가 2")
        insert("c", road = "서울특별시 중구 삼일대로 3", jibun = "서울특별시 중구 을지로2가 3")
        insert("d", road = "서울특별시 중구 신을지로 3", jibun = "서울특별시 중구 신당동 3")

        val groups = adapter.findAreaGroups("을지로").associate { it.title to (it.kind to it.count) }

        assertEquals(
            mapOf(
                "중구 을지로" to (AreaKind.ROAD to 2),
                "중구 을지로3가" to (AreaKind.DONG to 2),
                "중구 을지로2가" to (AreaKind.DONG to 1),
            ),
            groups,
        )
    }

    @Test
    fun `구 동을 이어 쓴 것과 구 이름도 찾는다`() {
        insert("a", road = "서울특별시 강남구 테헤란로 1", jibun = "서울특별시 강남구 역삼동 1")
        insert("b", road = "서울특별시 마포구 양화로 1", jibun = "서울특별시 마포구 서교동 1")

        assertEquals(listOf("강남구 역삼동"), adapter.findAreaGroups("강남구 역삼동").map { it.title })
        assertTrue(adapter.findAreaGroups("마포구").any { it.kind == AreaKind.GU && it.title == "마포구" && it.count == 1 })
    }

    @Test
    fun `주소는 번지 끝이 맞아야 하고 같은 주소는 하나로 묶는다`() {
        insert("a", road = "서울특별시 강남구 강남대로 396")
        insert("b", road = "서울특별시 강남구 강남대로 396")
        insert("c", road = "서울특별시 강남구 강남대로 39")
        insert("d", road = "서울특별시 강남구 강남대로 39-1")

        val by396 = adapter.findAddressGroups("강남대로 396")
        val by39 = adapter.findAddressGroups("강남대로 39").map { it.address }

        assertEquals(listOf("서울특별시 강남구 강남대로 396" to 2), by396.map { it.address to it.count })
        assertEquals(setOf("서울특별시 강남구 강남대로 39", "서울특별시 강남구 강남대로 39-1"), by39.toSet())
    }

    @Test
    fun `지번 주소로도 찾는다`() {
        insert("a", jibun = "서울특별시 강남구 역삼동 825-1")

        assertEquals(listOf("서울특별시 강남구 역삼동 825-1"), adapter.findAddressGroups("역삼동 825").map { it.address })
    }

    @Test
    fun `가게는 이름 같음 시작함 포함 순 같으면 리뷰 많은 순 id 순`() {
        val contains = insert("맛있는 국밥", reviewCount = 100)
        val prefixFew = insert("국밥집", reviewCount = 1)
        val prefixMany = insert("국밥천국", reviewCount = 50)
        val exact = insert("국밥")
        val tieA = insert("옛날국밥", reviewCount = 3)
        val tieB = insert("시장국밥", reviewCount = 3)

        val ids = adapter.findPlacesByName("국밥", 10).map { it.id }

        assertEquals(listOf(exact, prefixMany, prefixFew, contains, tieA, tieB), ids)
    }

    @Test
    fun `가게 결과에 상세에 필요한 값을 싣고 limit만큼만`() {
        insert("국밥 하나", road = "서울특별시 중구 세종대로 1", lat = 37.5, lng = 127.0, reviewCount = 7)
        repeat(3) { insert("국밥$it") }

        val places = adapter.findPlacesByName("국밥", 2)

        assertEquals(2, places.size)
        val first = adapter.findPlacesByName("국밥 하나", 1).single()
        assertEquals("KOREAN", first.category)
        assertEquals("서울특별시 중구 세종대로 1", first.roadAddress)
        assertEquals(7, first.reviewCount)
        assertEquals(37.5, first.lat, 1e-9)
    }

    @Test
    fun `퍼센트 밑줄 역슬래시는 글자 그대로 찾는다`() {
        insert("100% 국밥")
        insert("1000 국밥")
        insert("a_b 식당")
        insert("axb 식당")
        insert("a\\b 식당")

        assertEquals(listOf("100% 국밥"), adapter.findPlacesByName("0%", 10).map { it.name })
        assertEquals(listOf("a_b 식당"), adapter.findPlacesByName("a_", 10).map { it.name })
        assertEquals(listOf("a\\b 식당"), adapter.findPlacesByName("a\\", 10).map { it.name })
        assertTrue(adapter.findPlacesByName("%%", 10).isEmpty())
    }

    @Test
    fun `따옴표나 이모지 검색어도 오류 없이 빈 결과`() {
        insert("국밥")

        listOf("'; drop table restaurant; --", "🍜🍜").forEach {
            assertTrue(adapter.findPlacesByName(it, 10).isEmpty())
            assertTrue(adapter.findAreaGroups(it).isEmpty())
            assertTrue(adapter.findAddressGroups(it).isEmpty())
            assertEquals(0, adapter.findStationCluster(it).count)
        }
        assertEquals(1, adapter.findPlacesByName("국밥", 10).size)
    }

    @Test
    fun `비활성 음식점만 일치하면 아무것도 없다`() {
        insert("강남역 닫은집", road = "서울특별시 강남구 강남대로 396", jibun = "서울특별시 강남구 역삼동 1", active = false)

        assertTrue(adapter.findPlacesByName("닫은집", 10).isEmpty())
        assertTrue(adapter.findAreaGroups("역삼동").isEmpty())
        assertTrue(adapter.findAddressGroups("강남대로 396").isEmpty())
        assertEquals(0, adapter.findStationCluster("강남역").count)
    }
}

class EscapeLikeTest {

    @Test
    fun `퍼센트 밑줄 역슬래시 앞에 역슬래시를 붙인다`() {
        assertEquals("100\\% a\\_b c\\\\d", escapeLike("100% a_b c\\d"))
    }

    @Test
    fun `특수문자가 없으면 그대로`() {
        assertEquals("강남대로 396", escapeLike("강남대로 396"))
    }
}
