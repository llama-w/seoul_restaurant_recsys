package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.client.StubRecommendServer
import com.example.seoul_restaurant_recsys_place.adapter.out.client.respond
import org.junit.jupiter.api.AfterAll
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
import kotlin.test.Test
import kotlin.test.assertEquals

/** 가게 공개 일기 `GET /api/v1/places/{id}/reviews?cursor=` (spec/features/place-visit-diary.md). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class PublicReviewIntegrationTest {

    companion object {
        @Volatile
        private var authDown = false
        private val mapper = JsonMapper()

        // 유저 id n 의 닉네임은 "유저n"
        private val auth = StubRecommendServer { request, exchange ->
            if (authDown) {
                respond(exchange, 500, "{}")
            } else {
                val ids = mapper.readTree(request.body)["userIds"]
                val items = (0 until ids.size()).joinToString(",") { """{"id":${ids[it].asLong()},"nickname":"유저${ids[it].asLong()}"}""" }
                respond(exchange, 200, """{"code":200,"result":{"items":[$items]}}""")
            }
        }

        @JvmStatic
        @DynamicPropertySource
        fun authProperties(registry: DynamicPropertyRegistry) {
            registry.add("place.auth.base-url") { auth.baseUrl }
        }

        @JvmStatic
        @AfterAll
        fun stopAuth() = auth.close()
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private var open = 0L
    private var closed = 0L

    @BeforeEach
    fun fixture() {
        authDown = false
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        open = place("a", true)
        closed = place("b", false)
    }

    private fun place(name: String, active: Boolean): Long = jdbc.sql(
        "INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active) " +
            "VALUES ('test', :n, :n, 'KOREAN', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), :a) RETURNING id",
    ).param("n", name).param("a", active).query(Long::class.java).single()

    private fun diary(user: Long, rating: Int, day: String, visibility: String): Long = jdbc.sql(
        "INSERT INTO review (restaurant_id, user_id, rating, content, visited_on, visibility) VALUES (:r, :u, :rating, '한 줄', CAST(:d AS date), :v) RETURNING id",
    ).param("r", open).param("u", user).param("rating", rating).param("d", day).param("v", visibility).query(Long::class.java).single()

    private fun get(place: Long, user: String? = null, cursor: String? = null): MockHttpServletResponse =
        mockMvc.get("/api/v1/places/$place/reviews") {
            user?.let { header("X-User-Id", it) }
            cursor?.let { param("cursor", it) }
        }.andReturn().response

    private fun json(r: MockHttpServletResponse): JsonNode = mapper.readTree(r.contentAsString)

    @Test
    fun `로그인 없이 공개 일기만 간 날짜 최근순으로 받는다`() {
        val older = diary(7, 4, "2026-12-01", "PUBLIC")
        val newer = diary(8, 5, "2026-12-20", "PUBLIC")
        diary(9, 1, "2026-12-24", "PRIVATE")

        val r = get(open)
        val items = json(r)["result"]["items"]

        assertEquals(200, r.status)
        assertEquals(listOf(newer, older), items.toList().map { it["id"].asLong() })
        val first = items[0]
        assertEquals(setOf("id", "author", "rating", "content", "tags", "visitedOn", "mine"), first.propertyNames().asSequence().toSet())
        assertEquals(8, first["author"]["userId"].asLong())
        assertEquals("유저8", first["author"]["nickname"].asString())
        assertEquals(false, first["mine"].asBoolean())
    }

    @Test
    fun `로그인한 본인 일기만 mine이 true다`() {
        diary(7, 4, "2026-12-01", "PUBLIC")
        diary(8, 5, "2026-12-20", "PUBLIC")

        val mine = json(get(open, user = "7"))["result"]["items"].toList().map { it["author"]["userId"].asLong() to it["mine"].asBoolean() }
        assertEquals(listOf(8L to false, 7L to true), mine)
    }

    @Test
    fun `auth가 죽으면 이름은 맛집러다`() {
        diary(7, 4, "2026-12-01", "PUBLIC")
        authDown = true

        assertEquals("맛집러", json(get(open))["result"]["items"][0]["author"]["nickname"].asString())
    }

    @Test
    fun `없는 가게와 폐업한 가게는 404, 잘못된 커서는 400`() {
        listOf(closed, 999_999L).forEach { place ->
            val r = get(place)
            assertEquals(404, r.status)
            assertEquals("PLACE_RESTAURANT_NOT_FOUND", json(r)["result"]["errorCode"].asString())
        }
        val bad = get(open, cursor = "%%")
        assertEquals(400, bad.status)
        assertEquals("PLACE_INVALID_CURSOR", json(bad)["result"]["errorCode"].asString())
    }
}
