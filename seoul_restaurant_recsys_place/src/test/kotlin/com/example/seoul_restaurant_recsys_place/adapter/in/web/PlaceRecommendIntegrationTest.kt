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
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import kotlin.test.Test
import kotlin.test.assertEquals

/** PostGIS(Testcontainers) + recommend 스텁. 스텁 포트는 컨텍스트 생성 전에 고정한다. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class PlaceRecommendIntegrationTest {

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

    private var stub: StubRecommendServer? = null
    private val bbox = "126.9,37.5,127.1,37.6"

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        // 인기순: a(30) > b(20) > c(10) > d(0, id 순). inactive 와 outside 는 후보가 아니다
        insert("a", 127.0, 37.55, true, 30)
        insert("b", 127.01, 37.55, true, 20)
        insert("c", 127.02, 37.55, true, 10)
        insert("d", 127.03, 37.55, true, 0)
        insert("closed", 127.0, 37.56, false, 99)
        insert("outside", 128.5, 37.55, true, 99)
    }

    @AfterEach
    fun stopStub() {
        stub?.close()
    }

    private fun insert(name: String, lng: Double, lat: Double, active: Boolean, reviews: Int) {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active) " +
                "VALUES ('test', :n, :n, 'KOREAN', ST_SetSRID(ST_MakePoint(:lng, :lat), 4326), :a) RETURNING id",
        ).param("n", name).param("lng", lng).param("lat", lat).param("a", active).query(Long::class.java).single()
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count) VALUES (:id, :c)")
            .param("id", id).param("c", reviews).update()
    }

    private fun names(path: String, userId: String? = null): Pair<String, List<String>> {
        val body = mockMvc.get(path) { userId?.let { header("X-User-Id", it) } }
            .andReturn().response.contentAsString
        val result = JsonMapper().readTree(body)["result"]
        return result.path("strategy").asString() to result["items"].let { n -> (0 until n.size()).map { n.get(it)["name"].asString() } }
    }

    @Test
    fun `recommend가 후보를 역순으로 주면 bbox 안 영업 중 음식점만 역순으로, als`() {
        val mapper = JsonMapper()
        stub = StubRecommendServer(stubPort) { request, ex ->
            val ids = mapper.readTree(request.body)["candidateIds"].let { n -> (0 until n.size()).map { n.get(it).asLong() } }
            val body = mapper.writeValueAsString(
                mapOf("code" to 200, "result" to mapOf("strategy" to "als", "modelRunId" to 1, "rankedIds" to ids.reversed())),
            )
            respond(ex, 200, body)
        }

        val (strategy, items) = names("/api/v1/places/recommend?bbox=$bbox", "7")

        assertEquals("als", strategy)
        assertEquals(listOf("d", "c", "b", "a"), items)
    }

    @Test
    fun `recommend가 죽어 있으면 200 popularity이고 순서는 places와 같다`() {
        // 스텁을 띄우지 않음 → 연결 거부
        val (strategy, items) = names("/api/v1/places/recommend?bbox=$bbox&limit=3", "7")
        val (_, plain) = names("/api/v1/places?bbox=$bbox&limit=3")

        assertEquals("popularity", strategy)
        assertEquals(listOf("a", "b", "c"), items)
        assertEquals(plain, items)
    }

    @Test
    fun `필터 체인을 거친 X-Request-Id가 recommend 스텁에 그대로 도착한다`() {
        stub = StubRecommendServer(stubPort) { _, ex ->
            respond(ex, 200, """{"code":200,"result":{"strategy":"popularity","modelRunId":null,"rankedIds":[]}}""")
        }

        mockMvc.get("/api/v1/places/recommend?bbox=$bbox") {
            header("X-Request-Id", "r-1")
            header("X-User-Id", "7")
        }.andReturn()

        assertEquals("r-1", stub!!.requests.single().headers["x-request-id"])
    }
}
