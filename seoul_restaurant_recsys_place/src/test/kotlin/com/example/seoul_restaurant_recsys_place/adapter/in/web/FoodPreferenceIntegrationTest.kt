package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.persistence.FoodPreferencePersistenceAdapter
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.put
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 음식 목록·취향 API와 추천 반영 (spec/features/user-onboarding.md).
 * recommend 는 띄우지 않는다: 로그인 요청도 폴백 인기순이 바탕이 된다.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class FoodPreferenceIntegrationTest {

    companion object {
        private val unusedPort = ServerSocket(0).use { it.localPort }

        @JvmStatic
        @DynamicPropertySource
        fun properties(registry: DynamicPropertyRegistry) {
            registry.add("place.recommend.base-url") { "http://127.0.0.1:$unusedPort" }
            registry.add("place.recommend.engine") { "als" } // ALS 경로 (기본은 taste)
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()
    private val bbox = "126.9,37.5,127.1,37.6"
    private val ids = mutableMapOf<String, Long>()

    private fun JsonNode.elements(): List<JsonNode> = (0 until size()).map { get(it) }

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant, user_food_preference RESTART IDENTITY CASCADE").update()
        ids.clear()
        // 인기순: 한식 k1..k10 → 카페 c1 → 빵집 b1 → 초밥 s1..s3
        (1..10).forEach { insert("k$it", "KOREAN", "I20101", 100 - it) }
        insert("c1", "CAFE", "I21201", 50)
        insert("b1", "CAFE", "I21001", 40)
        (1..3).forEach { insert("s$it", "JAPANESE", "I20301", 10 - it) }
    }

    private fun insert(name: String, category: String, raw: String, reviews: Int) {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                "VALUES ('test', :n, :n, :c, :raw, ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true) RETURNING id",
        ).param("n", name).param("c", category).param("raw", raw).query(Long::class.java).single()
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count) VALUES (:id, :c)")
            .param("id", id).param("c", reviews).update()
        ids[name] = id
    }

    /** 그 유저가 한식 k{n} 들에 리뷰를 남긴다. */
    private fun reviews(userId: Long, restaurants: IntRange) {
        restaurants.forEach {
            jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on) VALUES (:r, :u, 5, CURRENT_DATE)")
                .param("r", ids.getValue("k$it")).param("u", userId).update()
        }
    }

    private fun get(path: String, userId: String? = null): Pair<Int, JsonNode> {
        val response = mockMvc.get(path) { userId?.let { header("X-User-Id", it) } }.andReturn().response
        return response.status to mapper.readTree(response.contentAsString)
    }

    private fun putPreferences(body: String, userId: String? = "7"): Pair<Int, JsonNode> {
        val response = mockMvc.put("/api/v1/places/preferences") {
            userId?.let { header("X-User-Id", it) }
            contentType = MediaType.APPLICATION_JSON
            content = body
        }.andReturn().response
        return response.status to mapper.readTree(response.contentAsString)
    }

    private fun names(body: JsonNode) = body["result"]["items"].elements().map { it["name"].asString() }

    private fun recommend(userId: String? = "7", extra: String = "") =
        get("/api/v1/places/recommend?bbox=$bbox&limit=20$extra", userId).second

    // ---- 음식 목록

    @Test
    fun `음식 목록은 로그인 없이 종류 8개, 음식 32개, 먼저 보일 12개`() {
        val (status, body) = get("/api/v1/places/food-types")
        val result = body["result"]

        assertEquals(200, status)
        assertEquals(8, result["groups"].size())
        assertEquals(32, result["groups"].elements().sumOf { it["items"].size() })
        assertEquals(12, result["featured"].size())
        assertEquals("PORK", result["featured"][0].asString())
        val sushi = result["groups"].elements().flatMap { it["items"].elements() }.single { it["code"].asString() == "SUSHI" }
        assertEquals("초밥/사시미", sushi["name"].asString())
    }

    // ---- 취향 API

    @Test
    fun `X-User-Id가 없으면 조회·저장 모두 401 PLACE_AUTH_REQUIRED이고 저장되지 않는다`() {
        val (getStatus, getBody) = get("/api/v1/places/preferences")
        val (putStatus, putBody) = putPreferences("""{"likes":["SUSHI"],"dislikes":[]}""", userId = null)

        assertEquals(401, getStatus)
        assertEquals("PLACE_AUTH_REQUIRED", getBody["result"]["errorCode"].asString())
        assertEquals(401, putStatus)
        assertEquals("PLACE_AUTH_REQUIRED", putBody["result"]["errorCode"].asString())
        assertEquals(0, jdbc.sql("SELECT count(*) FROM user_food_preference").query(Int::class.java).single())
    }

    @Test
    fun `저장한 적 없으면 onboarded=false, 저장하면 전체 교체이고 다른 유저는 그대로`() {
        val (_, before) = get("/api/v1/places/preferences", "7")
        assertEquals("""{"onboarded":false,"likes":[],"dislikes":[]}""", before["result"].toString())

        putPreferences("""{"likes":["SUSHI","PIZZA"],"dislikes":["CAFE"]}""")
        val (status, saved) = putPreferences("""{"likes":["SUSHI"],"dislikes":[]}""")
        val (_, after) = get("/api/v1/places/preferences", "7")
        val (_, other) = get("/api/v1/places/preferences", "8")

        assertEquals(200, status)
        assertEquals("""{"onboarded":true,"likes":["SUSHI"],"dislikes":[]}""", saved["result"].toString())
        assertEquals(saved["result"], after["result"])
        assertFalse(other["result"]["onboarded"].asBoolean())
    }

    @Test
    fun `빈 목록으로 저장해도 온보딩을 마친 것이다`() {
        putPreferences("""{"likes":[],"dislikes":[]}""")

        assertTrue(get("/api/v1/places/preferences", "7").second["result"]["onboarded"].asBoolean())
    }

    @Test
    fun `4개, 중복, 양쪽 겹침, 모르는 코드, 형식 오류는 400 PLACE_INVALID_PREFERENCE이고 저장되지 않는다`() {
        putPreferences("""{"likes":["SUSHI"],"dislikes":["CAFE"]}""")
        val invalid = listOf(
            """{"likes":["SUSHI","PIZZA","BURGER","PORK"],"dislikes":[]}""",
            """{"likes":[],"dislikes":["CAFE","BEER","PORK","BEEF"]}""",
            """{"likes":["SUSHI","SUSHI"],"dislikes":[]}""",
            """{"likes":["SUSHI"],"dislikes":["SUSHI"]}""",
            """{"likes":["NOPE"],"dislikes":[]}""",
            """{"likes":["SUSHI"]}""",
            """{"likes":"SUSHI","dislikes":[]}""",
            """{"likes":[1],"dislikes":[]}""",
            """{"likes":[null],"dislikes":[]}""",
            """[]""",
            """not json""",
            "",
        )
        for (body in invalid) {
            val (status, response) = putPreferences(body)
            assertEquals(400, status, body)
            assertEquals("PLACE_INVALID_PREFERENCE", response["result"]["errorCode"].asString(), body)
        }

        val (_, after) = get("/api/v1/places/preferences", "7")
        assertEquals("""{"onboarded":true,"likes":["SUSHI"],"dislikes":["CAFE"]}""", after["result"].toString())
    }

    // ---- 추천 반영

    @Test
    fun `최애 SUSHI, 리뷰 0건이면 preference이고 초밥 3곳이 앞쪽에 2대1로 놓인다`() {
        putPreferences("""{"likes":["SUSHI"],"dislikes":[]}""")

        val body = recommend()

        assertEquals("preference", body["result"]["strategy"].asString())
        assertEquals(listOf("s1", "s2", "k1", "s3", "k2", "k3"), names(body).take(6))
        assertEquals(15, names(body).size)
    }

    @Test
    fun `리뷰 4건이면 2대1이 적용되고 5건이면 적용되지 않는다`() {
        putPreferences("""{"likes":["SUSHI"],"dislikes":[]}""")
        reviews(7, 1..4)
        val four = recommend()
        reviews(7, 5..5)
        val five = recommend()

        assertEquals("preference", four["result"]["strategy"].asString())
        assertEquals("popularity", five["result"]["strategy"].asString())
        assertEquals((1..10).map { "k$it" } + listOf("c1", "b1", "s1", "s2", "s3"), names(five))
    }

    @Test
    fun `싫어하는 CAFE면 카페는 하나도 없고 업종 CAFE를 골라도 빵집만, 업종 목록 조회에는 나온다`() {
        putPreferences("""{"likes":[],"dislikes":["CAFE"]}""")

        val all = recommend()
        val cafeCategory = recommend(extra = "&category=CAFE")
        val (_, places) = get("/api/v1/places?bbox=$bbox&limit=50", "7")

        assertFalse("c1" in names(all))
        assertTrue("b1" in names(all))
        assertEquals("popularity", all["result"]["strategy"].asString())
        assertEquals(listOf("b1"), names(cafeCategory))
        assertTrue("c1" in places["result"]["items"].elements().map { it["name"].asString() })
    }

    @Test
    fun `취향이 없는 유저와 비로그인은 지금과 같다`() {
        putPreferences("""{"likes":["SUSHI"],"dislikes":["CAFE"]}""", userId = "8")
        val expected = (1..10).map { "k$it" } + listOf("c1", "b1", "s1", "s2", "s3")

        val none = recommend("7")
        val anonymous = recommend(null)

        assertEquals("popularity", none["result"]["strategy"].asString())
        assertEquals(expected, names(none))
        assertEquals("popularity", anonymous["result"]["strategy"].asString())
        assertEquals(expected, names(anonymous))
    }

    @Test
    fun `취향 테이블을 못 읽으면 추천은 취향 없이 200이고 WARN 로그를 남긴다`() {
        putPreferences("""{"likes":["SUSHI"],"dislikes":["CAFE"]}""")
        jdbc.sql("ALTER TABLE user_food_preference RENAME TO user_food_preference_gone").update()
        try {
            LogCapture(FoodPreferencePersistenceAdapter::class.java).use { logs ->
                val (status, body) = get("/api/v1/places/recommend?bbox=$bbox&limit=20", "7")

                assertEquals(200, status)
                assertEquals("popularity", body["result"]["strategy"].asString())
                assertTrue("c1" in names(body))
                assertEquals("WARN", logs.withMessage("food preference read failed").single().level.toString())
            }
        } finally {
            jdbc.sql("ALTER TABLE user_food_preference_gone RENAME TO user_food_preference").update()
        }
    }
}
