package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 내 일기 목록 `GET /api/v1/places/reviews/mine?cursor=` (spec/features/place-visit-diary.md). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class MyReviewIntegrationTest {

    companion object {
        private val unusedPort = ServerSocket(0).use { it.localPort }

        @JvmStatic
        @DynamicPropertySource
        fun properties(registry: DynamicPropertyRegistry) {
            registry.add("place.recommend.base-url") { "http://127.0.0.1:$unusedPort" }
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()
    private val ids = mutableListOf<Long>()

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        ids.clear()
        (1..2).forEach { n ->
            ids += jdbc.sql(
                "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                    "VALUES ('test', :n, :n, 'KOREAN', 'I20105', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), :active) RETURNING id",
            ).param("n", "r$n").param("active", n == 1).query(Long::class.java).single()
        }
    }

    private fun diary(user: Long, restaurant: Long, rating: Int, day: String, content: String? = null, vararg tags: String): Long {
        val id = jdbc.sql(
            "INSERT INTO review (restaurant_id, user_id, rating, content, visited_on) " +
                "VALUES (:r, :u, :rating, :c, CAST(:d AS date)) RETURNING id",
        ).param("r", restaurant).param("u", user).param("rating", rating).param("c", content).param("d", day)
            .query(Long::class.java).single()
        tags.forEach { jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:i, :t)").param("i", id).param("t", it).update() }
        return id
    }

    private fun mine(user: String?, cursor: String? = null, placeId: String? = null): MockHttpServletResponse =
        mockMvc.get("/api/v1/places/reviews/mine") {
            user?.let { header("X-User-Id", it) }
            cursor?.let { param("cursor", it) }
            placeId?.let { param("placeId", it) }
        }.andReturn().response

    private fun places(user: String?): MockHttpServletResponse =
        mockMvc.get("/api/v1/places/reviews/mine/places") { user?.let { header("X-User-Id", it) } }.andReturn().response

    private fun json(response: MockHttpServletResponse): JsonNode = mapper.readTree(response.contentAsString)

    @Test
    fun `항목은 간 날짜 최근순이고 일기 필드와 가게 요약이 있다`() {
        diary(7, ids[0], 3, "2026-12-01")
        val latest = diary(7, ids[0], 5, "2026-12-20", "또 왔다", "SOLO")
        diary(8, ids[0], 1, "2026-12-24")

        val body = json(mine("7"))
        val items = body["result"]["items"]

        assertEquals(2, items.size())
        val first = items[0]
        assertEquals(latest, first["id"].asLong())
        assertEquals(setOf("id", "rating", "content", "tags", "visitedOn", "createdAt", "place"), first.propertyNames().asSequence().toSet())
        assertEquals("또 왔다", first["content"].asString())
        assertEquals("2026-12-20", first["visitedOn"].asString())
        assertEquals("SOLO", first["tags"][0].asString())
        assertEquals(ids[0], first["place"]["id"].asLong())
        assertTrue(body["result"]["nextCursor"].isNull)
    }

    @Test
    fun `내 일기 응답에 visibility가 없다`() {
        diary(7, ids[0], 3, "2026-12-01")

        assertTrue(!json(mine("7"))["result"]["items"][0].has("visibility"))
    }

    @Test
    fun `25편은 20편과 5편으로 나뉘고 겹치거나 빠지지 않는다`() {
        val written = (1..25).map { diary(7, ids[0], 4, "2026-12-%02d".format(it)) }

        val first = json(mine("7"))["result"]
        val second = json(mine("7", first["nextCursor"].asString()))["result"]

        val seen = (first["items"].toList() + second["items"].toList()).map { it["id"].asLong() }
        assertEquals(20, first["items"].size())
        assertEquals(5, second["items"].size())
        assertEquals(written.reversed(), seen)
        assertTrue(second["nextCursor"].isNull)
    }

    @Test
    fun `폐업한 가게의 일기도 나온다`() {
        diary(7, ids[1], 4, "2026-12-01")

        assertEquals(ids[1], json(mine("7"))["result"]["items"][0]["place"]["id"].asLong())
    }

    @Test
    fun `잘못된 커서는 400 PLACE_INVALID_CURSOR, 헤더가 없으면 401`() {
        val bad = mine("7", "%%")
        assertEquals(400, bad.status)
        assertEquals("PLACE_INVALID_CURSOR", json(bad)["result"]["errorCode"].asString())
        assertEquals(401, mine(null).status)
    }

    @Test
    fun `places 로그인 없으면 401`() {
        assertEquals(401, places(null).status)
    }

    @Test
    fun `places는 가게마다 방문 수와 latest를 준다`() {
        diary(7, ids[0], 3, "2026-12-01")
        val latest = diary(7, ids[0], 5, "2026-12-20", "또 왔다", "SOLO")

        val items = json(places("7"))["result"]["items"]

        assertEquals(1, items.size())
        val first = items[0]
        assertEquals(setOf("place", "visitCount", "latest"), first.propertyNames().asSequence().toSet())
        assertEquals(ids[0], first["place"]["id"].asLong())
        assertEquals(2, first["visitCount"].asInt())
        assertEquals(setOf("id", "visitedOn", "rating", "content", "tags"), first["latest"].propertyNames().asSequence().toSet())
        assertEquals(latest, first["latest"]["id"].asLong())
        assertEquals("2026-12-20", first["latest"]["visitedOn"].asString())
        assertEquals("SOLO", first["latest"]["tags"][0].asString())
    }

    @Test
    fun `placeId=7이면 7번 가게 일기만 최근순`() {
        jdbc.sql(
            "INSERT INTO restaurant (id, source, source_id, name, category_code, geom, is_active) OVERRIDING SYSTEM VALUE " +
                "VALUES (7, 'test', 'r7', 'r7', 'KOREAN', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true)",
        ).update()
        diary(7, ids[0], 3, "2026-12-24")
        val old = diary(7, 7, 4, "2026-12-01")
        val latest = diary(7, 7, 5, "2026-12-20")
        diary(8, 7, 5, "2026-12-22")

        val found = json(mine("7", placeId = "7"))["result"]["items"].toList().map { it["id"].asLong() }

        assertEquals(listOf(latest, old), found)
    }

    @Test
    fun `placeId abc와 0은 400 PLACE_INVALID_RESTAURANT_ID`() {
        listOf("abc", "0").forEach { placeId ->
            val response = mine("7", placeId = placeId)
            assertEquals(400, response.status, "placeId=$placeId")
            assertEquals("PLACE_INVALID_RESTAURANT_ID", json(response)["result"]["errorCode"].asString())
        }
    }

    @Test
    fun `placeId와 cursor를 같이 주면 그 가게 안에서 다음 쪽`() {
        val written = (1..25).map { diary(7, ids[0], 4, "2026-12-%02d".format(it)) }
        (1..25).forEach { diary(7, ids[1], 4, "2026-12-%02d".format(it)) }

        val first = json(mine("7", placeId = ids[0].toString()))["result"]
        val second = json(mine("7", first["nextCursor"].asString(), ids[0].toString()))["result"]

        val seen = (first["items"].toList() + second["items"].toList()).map { it["id"].asLong() }
        assertEquals(written.reversed(), seen)
        assertTrue(second["nextCursor"].isNull)
    }
}
