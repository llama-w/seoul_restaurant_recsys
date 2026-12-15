package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.client.StubRecommendServer
import com.example.seoul_restaurant_recsys_place.adapter.out.client.respond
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
import kotlin.test.assertTrue

/**
 * 업종별 추천 (place-category-recommend.md). 후보 상한을 3으로 줄여
 * "인기순 앞 N개에 없는 업종도 그 업종으로 부르면 나온다"를 작은 fixture로 확인한다.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class PlaceCategoryRecommendIntegrationTest {

    companion object {
        private val stubPort = ServerSocket(0).use { it.localPort }

        @JvmStatic
        @DynamicPropertySource
        fun properties(registry: DynamicPropertyRegistry) {
            registry.add("place.recommend.base-url") { "http://127.0.0.1:$stubPort" }
            registry.add("place.recommend.engine") { "als" } // ALS 경로 (기본은 taste)
            registry.add("place.recommend.candidate-limit") { 3 }
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()

    private fun JsonNode.elements(): List<JsonNode> = (0 until size()).map { get(it) }
    private var stub: StubRecommendServer? = null
    private val bbox = "126.9,37.5,127.1,37.6"

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        // 인기순 앞 3개는 모두 한식. 카페 2곳은 후보 상한(3) 밖이다
        insert("k1", "KOREAN", 127.0, 30)
        insert("k2", "KOREAN", 127.01, 20)
        insert("k3", "KOREAN", 127.02, 10)
        insert("cafe1", "CAFE", 127.03, 5)
        insert("cafe2", "CAFE", 127.04, 1)
    }

    @AfterEach
    fun stopStub() {
        stub?.close()
    }

    private fun insert(name: String, category: String, lng: Double, reviews: Int) {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active) " +
                "VALUES ('test', :n, :n, :c, ST_SetSRID(ST_MakePoint(:lng, 37.55), 4326), true) RETURNING id",
        ).param("n", name).param("c", category).param("lng", lng).query(Long::class.java).single()
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count) VALUES (:id, :c)")
            .param("id", id).param("c", reviews).update()
    }

    /** 후보를 역순으로 돌려주는 als 스텁. */
    private fun reverseStub() = StubRecommendServer(stubPort) { request, ex ->
        val ids = mapper.readTree(request.body)["candidateIds"].elements().map { it.asLong() }
        val body = mapper.writeValueAsString(
            mapOf("code" to 200, "result" to mapOf("strategy" to "als", "modelRunId" to 1, "rankedIds" to ids.reversed())),
        )
        respond(ex, 200, body)
    }

    private fun call(path: String, userId: String? = null): Pair<Int, JsonNode> {
        val response = mockMvc.get(path) { userId?.let { header("X-User-Id", it) } }.andReturn().response
        return response.status to mapper.readTree(response.contentAsString)["result"]
    }

    private fun JsonNode.names() = this["items"].elements().map { it["name"].asString() }

    private fun categoryIdsSentToStub(): List<Long> {
        val ids = jdbc.sql("SELECT id FROM restaurant WHERE category_code = 'CAFE'").query(Long::class.java).list().filterNotNull()
        assertTrue(ids.isNotEmpty())
        return ids
    }

    @Test
    fun `category=CAFE면 모든 항목이 CAFE이고 recommend에 넘긴 후보도 CAFE뿐이고 als 취향 순이다`() {
        stub = reverseStub()

        val (status, result) = call("/api/v1/places/recommend?bbox=$bbox&category=CAFE", "7")

        assertEquals(200, status)
        assertEquals("als", result["strategy"].asString())
        assertEquals(listOf("cafe2", "cafe1"), result.names())
        assertTrue(result["items"].elements().all { it["category"].asString() == "CAFE" })
        val sent = mapper.readTree(stub!!.requests.single().body)["candidateIds"].elements().map { it.asLong() }
        assertEquals(categoryIdsSentToStub().toSet(), sent.toSet())
    }

    @Test
    fun `인기순 앞 후보 상한 밖의 업종도 그 업종으로 부르면 나온다`() {
        val (_, all) = call("/api/v1/places/recommend?bbox=$bbox")
        val (_, cafes) = call("/api/v1/places/recommend?bbox=$bbox&category=CAFE")

        assertEquals(listOf("k1", "k2", "k3"), all.names())
        assertEquals(listOf("cafe1", "cafe2"), cafes.names())
    }

    @Test
    fun `비로그인이면 category를 줘도 popularity이고 recommend를 부르지 않는다`() {
        stub = reverseStub()

        val (_, result) = call("/api/v1/places/recommend?bbox=$bbox&category=CAFE")

        assertEquals("popularity", result["strategy"].asString())
        assertEquals(listOf("cafe1", "cafe2"), result.names())
        assertEquals(0, stub!!.requests.size)
    }

    @Test
    fun `없는 category나 빈 값이면 400 PLACE_INVALID_CATEGORY`() {
        listOf("NOPE", "").forEach { code ->
            val (status, result) = call("/api/v1/places/recommend?bbox=$bbox&category=$code", "7")
            assertEquals(400, status, "category=$code")
            assertEquals("PLACE_INVALID_CATEGORY", result["errorCode"].asString())
        }
    }

    @Test
    fun `bbox 안에 그 업종이 없으면 200 빈 items이고 recommend를 호출하지 않는다`() {
        stub = reverseStub()

        val (status, result) = call("/api/v1/places/recommend?bbox=$bbox&category=JAPANESE", "7")

        assertEquals(200, status)
        assertEquals(0, result["items"].size())
        assertEquals(0, stub!!.requests.size)
    }
}
