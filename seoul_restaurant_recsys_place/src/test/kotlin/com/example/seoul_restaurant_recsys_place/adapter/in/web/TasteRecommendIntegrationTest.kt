package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.client.StubRecommendServer
import com.example.seoul_restaurant_recsys_place.adapter.out.client.respond
import com.example.seoul_restaurant_recsys_place.adapter.out.persistence.FoodPreferencePersistenceAdapter
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 취향 추천, 기본 engine=taste (spec/features/place-taste-recommend.md, front-map-dots.md).
 * recommend 스텁은 부르면 기록만 하고 als 로 답한다: 불리지 않아야 한다.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class TasteRecommendIntegrationTest {

    companion object {
        private val stubPort = ServerSocket(0).use { it.localPort }

        @JvmStatic
        @DynamicPropertySource
        fun properties(registry: DynamicPropertyRegistry) {
            registry.add("place.recommend.base-url") { "http://127.0.0.1:$stubPort" }
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()

    // 가운데 (127.0, 37.55)
    private val bbox = "126.95,37.52,127.05,37.58"
    private val ids = mutableMapOf<String, Long>()
    private var stub: StubRecommendServer? = null

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant, user_food_preference RESTART IDENTITY CASCADE").update()
        ids.clear()
        // 한식 k1..k10, 초밥 s1..s10, 국수 n1..n3: 번호가 클수록 가운데에서 동쪽으로 멀다. 리뷰는 모두 0
        (1..10).forEach { insert("k$it", "KOREAN", "I20101", it) }
        (1..10).forEach { insert("s$it", "JAPANESE", "I20301", it) }
        (1..3).forEach { insert("n$it", "KOREAN", "I20105", it) }
    }

    @AfterEach
    fun stopStub() {
        stub?.close()
    }

    private fun insert(name: String, category: String, raw: String, step: Int) {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                "VALUES ('test', :n, :n, :c, :raw, ST_SetSRID(ST_MakePoint(:lng, 37.55), 4326), true) RETURNING id",
        ).param("n", name).param("c", category).param("raw", raw).param("lng", 127.0 + step * 0.001).query(Long::class.java).single()
        ids[name] = id
    }

    private fun prefer(userId: Long, likes: String, dislikes: String = "") {
        jdbc.sql(
            "INSERT INTO user_food_preference (user_id, likes, dislikes, updated_at) " +
                "VALUES (:u, string_to_array(:l, ','), string_to_array(:d, ','), now())",
        ).param("u", userId).param("l", likes).param("d", dislikes).update()
    }

    private fun review(userId: Long, name: String, rating: Int) {
        jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on) VALUES (:r, :u, :rating, CURRENT_DATE)")
            .param("r", ids.getValue(name)).param("u", userId).param("rating", rating).update()
    }

    private fun recommend(userId: String? = "7", limit: Int = 20): Pair<String, List<String>> {
        val response = mockMvc.get("/api/v1/places/recommend?bbox=$bbox&limit=$limit") { userId?.let { header("X-User-Id", it) } }
            .andReturn().response
        assertEquals(200, response.status)
        val result: JsonNode = mapper.readTree(response.contentAsString)["result"]
        return result["strategy"].asString() to (0 until result["items"].size()).map { result["items"][it]["name"].asString() }
    }

    private fun recordingStub(): StubRecommendServer = StubRecommendServer(stubPort) { _, ex ->
        respond(ex, 200, """{"code":200,"result":{"strategy":"als","modelRunId":1,"rankedIds":[]}}""")
    }.also { stub = it }

    @Test
    fun `최애 SUSHI, 리뷰 0건이면 preference, 초밥 2 나머지 1이고 recommend를 부르지 않는다`() {
        prefer(7, "SUSHI")
        val recorder = recordingStub()

        val (strategy, items) = recommend(limit = 15)

        assertEquals("preference", strategy)
        assertEquals(listOf(true, true, false, true, true, false), items.take(6).map { it.startsWith("s") })
        assertEquals(10, items.count { it.startsWith("s") })
        assertEquals(0, recorder.requests.size)
    }

    @Test
    fun `recommend가 꺼져 있어도 결과가 같다`() {
        prefer(7, "SUSHI")
        val up = recordingStub().use { recommend() }
        stub = null

        val down = recommend()

        assertEquals(up, down)
    }

    @Test
    fun `국수집에 5점이면 국수집이 위로, 1점이면 그 가게는 빠지고 다른 국수집은 아래로, 2점이면 빠지지 않고 아래로`() {
        review(7, "n2", 5)
        val (_, loved) = recommend()
        jdbc.sql("UPDATE review SET rating = 1 WHERE user_id = 7").update()
        val (strategy, hated) = recommend(limit = 50)
        jdbc.sql("UPDATE review SET rating = 2 WHERE user_id = 7").update()
        val (_, disliked) = recommend(limit = 50)

        assertEquals(listOf(true, true, false, true), loved.take(4).map { it.startsWith("n") })
        assertEquals("preference", strategy)
        assertFalse("n2" in hated)
        assertEquals(setOf("n1", "n3"), hated.takeLast(2).toSet())
        assertEquals(setOf("n1", "n2", "n3"), disliked.takeLast(3).toSet())
    }

    @Test
    fun `싫어하는 음식과 1점 가게는 나오지 않는다`() {
        prefer(7, "", "SUSHI")
        review(7, "k3", 1)

        val (_, items) = recommend(limit = 50)

        assertTrue(items.none { it.startsWith("s") })
        assertFalse("k3" in items)
    }

    @Test
    fun `취향 없는 유저와 비로그인은 평판 순(좋은 리뷰, 리뷰 없음, 1점 리뷰)이고 popularity`() {
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, 10, 4.5)")
            .param("id", ids.getValue("k10")).update()
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, 1, 1.0)")
            .param("id", ids.getValue("k1")).update()
        prefer(8, "SUSHI")

        val none = recommend("7", limit = 50)
        val anonymous = recommend(null, limit = 50)

        listOf(none, anonymous).forEach { (strategy, items) ->
            assertEquals("popularity", strategy)
            assertEquals("k10", items.first())
            assertEquals("k1", items.last())
        }
    }

    @Test
    fun `취향을 못 읽으면 추천은 취향 없이 200 popularity이고 WARN 로그를 남긴다`() {
        prefer(7, "SUSHI")
        jdbc.sql("ALTER TABLE user_food_preference RENAME TO user_food_preference_gone").update()
        try {
            LogCapture(FoodPreferencePersistenceAdapter::class.java).use { logs ->
                val (strategy, _) = recommend()

                assertEquals("popularity", strategy)
                assertEquals("WARN", logs.withMessage("food preference read failed").single().level.toString())
            }
        } finally {
            jdbc.sql("ALTER TABLE user_food_preference_gone RENAME TO user_food_preference").update()
        }
    }
}
