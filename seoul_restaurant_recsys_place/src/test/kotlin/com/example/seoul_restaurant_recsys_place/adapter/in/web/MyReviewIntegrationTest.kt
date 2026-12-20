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

/** 내 리뷰 목록 API (spec/features/place-my-reviews.md). */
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
        (1..4).forEach { n ->
            ids += jdbc.sql(
                "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                    "VALUES ('test', :n, :n, 'KOREAN', 'I20105', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true) RETURNING id",
            ).param("n", "r$n").query(Long::class.java).single()
        }
    }

    private fun review(user: Long, restaurant: Long, rating: Int, at: String, vararg tags: String): Long {
        val id = jdbc.sql(
            "INSERT INTO review (restaurant_id, user_id, rating, created_at) VALUES (:r, :u, :rating, CAST(:at AS timestamptz)) RETURNING id",
        ).param("r", restaurant).param("u", user).param("rating", rating).param("at", at).query(Long::class.java).single()
        tags.forEach { jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:i, :t)").param("i", id).param("t", it).update() }
        return id
    }

    private fun mine(user: String?): MockHttpServletResponse =
        mockMvc.get("/api/v1/places/reviews/mine") { user?.let { header("X-User-Id", it) } }.andReturn().response

    private fun json(response: MockHttpServletResponse): JsonNode = mapper.readTree(response.contentAsString)

    private fun items(response: MockHttpServletResponse): JsonNode = json(response)["result"]["items"]

    @Test
    fun `리뷰 3개는 최근 순이고 별점 선택 버튼 쓴 시각 가게 정보가 있다`() {
        review(7, ids[0], 3, "2026-12-16T10:00:00Z")
        val newest = review(7, ids[2], 4, "2026-12-18T10:20:30Z", "VALUE", "SOLO")
        review(7, ids[1], 5, "2026-12-17T10:00:00Z", "CLEAN")

        val response = mine("7")

        assertEquals(200, response.status)
        val list = items(response)
        assertEquals(3, list.size())
        assertEquals(listOf("r3", "r2", "r1"), (0 until 3).map { list[it]["place"]["name"].asString() })
        val first = list[0]
        assertEquals(newest, first["reviewId"].asLong())
        assertEquals(4, first["rating"].asInt())
        assertEquals(listOf("SOLO", "VALUE"), (0 until first["tags"].size()).map { first["tags"][it].asString() })
        assertEquals("2026-12-18T10:20:30Z", first["createdAt"].asString())
        assertEquals(
            setOf("id", "name", "category", "lat", "lng", "reviewCount", "ratingAvg", "roadAddress"),
            first["place"].propertyNames().toSet(),
        )
    }

    @Test
    fun `다른 사람의 리뷰는 나오지 않는다`() {
        review(7, ids[0], 3, "2026-12-16T10:00:00Z")
        review(8, ids[1], 5, "2026-12-17T10:00:00Z")

        val list = items(mine("7"))

        assertEquals(1, list.size())
        assertEquals("r1", list[0]["place"]["name"].asString())
    }

    @Test
    fun `리뷰가 없으면 200과 빈 items`() {
        val response = mine("7")

        assertEquals(200, response.status)
        assertEquals(0, items(response).size())
    }

    @Test
    fun `X-User-Id가 없으면 401, 숫자가 아니면 400이다 (즐겨찾기와 같다)`() {
        val missing = mine(null)
        val invalid = mine("abc")

        assertEquals(401, missing.status)
        assertEquals("PLACE_AUTH_REQUIRED", json(missing)["result"]["errorCode"].asString())
        assertEquals(400, invalid.status)
        assertEquals("PLACE_INVALID_USER_ID", json(invalid)["result"]["errorCode"].asString())
    }

    @Test
    fun `리뷰 101개면 최근 100개만 나온다`() {
        jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                "SELECT 'test', 'b' || g, 'b' || g, 'KOREAN', 'I20105', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true FROM generate_series(1, 101) g",
        ).update()
        jdbc.sql(
            "INSERT INTO review (restaurant_id, user_id, rating, created_at) " +
                "SELECT id, 7, 3, now() - make_interval(mins => CAST(split_part(name, 'b', 2) AS int)) FROM restaurant WHERE name LIKE 'b%'",
        ).update()

        val list = items(mine("7"))

        assertEquals(100, list.size())
        assertEquals("b1", list[0]["place"]["name"].asString())
        assertEquals("b100", list[99]["place"]["name"].asString())
    }

    @Test
    fun `선택 버튼 없이 쓴 리뷰는 tags가 빈 배열이다`() {
        review(7, ids[0], 3, "2026-12-16T10:00:00Z")

        val tags = items(mine("7"))[0]["tags"]

        assertEquals(true, tags.isArray)
        assertEquals(0, tags.size())
    }
}
