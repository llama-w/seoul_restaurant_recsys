package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.context.TestPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 메뉴 인수 조건 (spec/features/place-menus.md). 후보 상한을 줄여 "가게가 상한을 넘는 화면"을 적은 데이터로 만든다. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
@TestPropertySource(properties = ["place.recommend.candidate-limit=10"])
class PlaceMenuIntegrationTest {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()
    private val bbox = "126.95,37.52,127.05,37.58"

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant, user_food_preference RESTART IDENTITY CASCADE").update()
    }

    private fun insert(name: String, step: Int = 0, raw: String = "I20101", active: Boolean = true): Long = jdbc.sql(
        "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
            "VALUES ('test', :n, :n, 'KOREAN', :raw, ST_SetSRID(ST_MakePoint(:lng, 37.55), 4326), :active) RETURNING id",
    ).param("n", name).param("raw", raw).param("lng", 127.0 + step * 0.0001).param("active", active)
        .query(Long::class.java).single()

    private fun addMenus(id: Long, count: Int) {
        // 넣은 순서와 position 을 거꾸로 해 position 순서를 확인한다
        (count - 1 downTo 0).forEach { i ->
            jdbc.sql(
                "INSERT INTO restaurant_menu (restaurant_id, source, source_id, name, price, position) " +
                    "VALUES (:r, 'seoul_tourism_2022', :s, :n, :p, :i)",
            ).param("r", id).param("s", "$id-$i").param("n", "메뉴$i").param("p", if (i == 0) 9000 else null).param("i", i).update()
        }
    }

    private fun get(path: String, userId: Long? = null): MockHttpServletResponse =
        mockMvc.get("/api/v1/places$path") { userId?.let { header("X-User-Id", it.toString()) } }.andReturn().response

    private fun result(response: MockHttpServletResponse): JsonNode {
        assertEquals(200, response.status)
        return mapper.readTree(response.contentAsString)["result"]
    }

    private fun names(path: String, userId: Long? = null): List<String> {
        val items = result(get(path, userId))["items"]
        return (0 until items.size()).map { items[it]["name"].asString() }
    }

    @Test
    fun `메뉴를 순서대로 최대 100개, 출처와 기준 연도와 함께 준다`() {
        val id = insert("통영굴밥")
        addMenus(id, 101)

        val result = result(get("/$id"))

        assertEquals("통영굴밥", result["place"]["name"].asString())
        val menus = result["menus"]
        assertEquals((0 until 100).map { "메뉴$it" }, (0 until menus["items"].size()).map { menus["items"][it]["name"].asString() })
        assertEquals(9000, menus["items"][0]["price"].asInt())
        assertTrue(menus["items"][1]["price"].isNull)
        assertEquals("서울관광재단", menus["source"].asString())
        assertEquals("2022", menus["asOf"].asString())
    }

    @Test
    fun `메뉴가 없는 가게는 빈 배열, 없거나 문 닫은 가게는 404`() {
        val open = insert("메뉴없음")
        val closed = insert("폐업", active = false)
        addMenus(closed, 1)

        assertEquals(0, result(get("/$open"))["menus"]["items"].size())
        assertEquals(404, get("/$closed").status)
        assertEquals(404, get("/999999").status)
    }

    @Test
    fun `상세 경로가 추천, 즐겨찾기, 공개 리스트 경로를 가리지 않는다`() {
        assertEquals(200, get("/recommend?bbox=$bbox").status)
        assertEquals(200, get("/bookmarks", userId = 7).status)
        assertEquals(200, get("/public-lists").status)
    }

    @Test
    fun `같은 점수면 메뉴 있는 가게가 먼저고, 후보 상한을 넘어도 빠지지 않는다`() {
        (1..15).forEach { insert("n$it", it) }
        // 가운데에서 가장 멀어 거리로만 고르면 후보 10곳에 들지 못한다
        addMenus(insert("메뉴", 40), 1)

        assertEquals("메뉴", names("/recommend?bbox=$bbox&limit=5").first())
    }

    @Test
    fun `평이 좋은 가게와 최애 음식은 메뉴가 없어도 먼저다`() {
        addMenus(insert("메뉴", 1), 1)
        val loved = insert("좋은평", 2)
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, 1, 5.0)").param("id", loved).update()
        insert("국수", 3, raw = "I20105")
        jdbc.sql(
            "INSERT INTO user_food_preference (user_id, likes, dislikes, updated_at) VALUES (7, ARRAY['NOODLE'], ARRAY[]::varchar[], now())",
        ).update()

        assertEquals(listOf("좋은평", "메뉴", "국수"), names("/recommend?bbox=$bbox&limit=5").let { it.take(2) + it.last() })
        assertEquals("국수", names("/recommend?bbox=$bbox&limit=5", userId = 7).first())
    }

    @Test
    fun `bbox 조회 순서는 메뉴와 상관없다`() {
        insert("a", 1)
        addMenus(insert("b", 2), 1)

        assertEquals(listOf("a", "b"), names("?bbox=$bbox"))
    }
}
