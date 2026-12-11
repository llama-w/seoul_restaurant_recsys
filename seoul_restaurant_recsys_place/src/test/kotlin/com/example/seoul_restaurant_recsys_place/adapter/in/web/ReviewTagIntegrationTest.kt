package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 리뷰 선택 버튼 인수 조건 (spec/features/place-review-tags.md). 기본 engine=taste, recommend 서버는 꺼 둔다. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class ReviewTagIntegrationTest {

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
    private val bbox = "126.95,37.52,127.05,37.58"
    private val ids = mutableMapOf<String, Long>()

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review_tag, review, restaurant_stat, restaurant, user_food_preference RESTART IDENTITY CASCADE").update()
        ids.clear()
        (1..4).forEach { insert("c$it", "CAFE", "I21201", it) }
        (1..4).forEach { insert("n$it", "KOREAN", "I20105", it + 4) }
    }

    private fun insert(name: String, category: String, raw: String, step: Int) {
        ids[name] = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom) " +
                "VALUES ('test', :n, :n, :c, :raw, ST_SetSRID(ST_MakePoint(:lng, 37.55), 4326)) RETURNING id",
        ).param("n", name).param("c", category).param("raw", raw).param("lng", 127.0 + step * 0.001)
            .query(Long::class.java).single()
    }

    private fun review(user: Long, place: String, body: String): MockHttpServletResponse =
        mockMvc.post("/api/v1/places/${ids.getValue(place)}/reviews") {
            header("X-User-Id", user.toString())
            contentType = MediaType.APPLICATION_JSON
            content = body
        }.andReturn().response

    private fun tags(id: Any): MockHttpServletResponse = mockMvc.get("/api/v1/places/$id/review-tags").andReturn().response

    private fun json(response: MockHttpServletResponse): JsonNode = mapper.readTree(response.contentAsString)

    private fun items(place: String): List<Pair<String, Int>> {
        val response = tags(ids.getValue(place))
        assertEquals(200, response.status)
        val items = json(response)["result"]["items"]
        return (0 until items.size()).map { items[it]["tag"].asString() to items[it]["count"].asInt() }
    }

    private fun reviewRows(): Int = jdbc.sql("SELECT count(*) FROM review").query(Int::class.java).single()

    private fun recommend(user: Long): List<String> {
        val response = mockMvc.get("/api/v1/places/recommend?bbox=$bbox&limit=20") { header("X-User-Id", user.toString()) }
            .andReturn().response
        assertEquals(200, response.status)
        val items = json(response)["result"]["items"]
        return (0 until items.size()).map { items[it]["name"].asString() }
    }

    @Test
    fun `버튼 2개를 고르고 등록하면 각 1명으로 보인다`() {
        assertEquals(201, review(7, "c1", """{"rating":4,"tags":["SOLO","VALUE"]}""").status)

        assertEquals(setOf("SOLO" to 1, "VALUE" to 1), items("c1").toSet())
    }

    @Test
    fun `버튼을 고르지 않거나 tags 없는 예전 요청도 그대로 등록되고 개수는 비어 있다`() {
        assertEquals(201, review(7, "c1", """{"rating":4,"tags":[]}""").status)
        assertEquals(201, review(8, "c1", """{"rating":5,"content":"좋아요"}""").status)

        assertEquals(2, reviewRows())
        assertEquals(emptyList(), items("c1"))
    }

    @Test
    fun `모르는 코드면 400이고 리뷰도 저장되지 않는다`() {
        val response = review(7, "c1", """{"rating":4,"tags":["SOLO","NOISY"]}""")

        assertEquals(400, response.status)
        assertEquals("PLACE_INVALID_REVIEW", json(response)["result"]["errorCode"].asString())
        assertEquals(0, reviewRows())
        assertEquals(emptyList(), items("c1"))
    }

    @Test
    fun `같은 코드 두 번이면 하나만 저장된다`() {
        assertEquals(201, review(7, "c1", """{"rating":4,"tags":["SOLO","SOLO"]}""").status)

        assertEquals(listOf("SOLO" to 1), items("c1"))
    }

    @Test
    fun `여러 명의 리뷰는 많은 순으로 나오고 0명은 없다`() {
        review(1, "c1", """{"rating":5,"tags":["CLEAN","SOLO"]}""")
        review(2, "c1", """{"rating":4,"tags":["SOLO","WAITING"]}""")
        review(3, "c1", """{"rating":3,"tags":["SOLO","WAITING"]}""")
        review(4, "c2", """{"rating":3,"tags":["GROUP"]}""")

        assertEquals(listOf("SOLO" to 3, "WAITING" to 2, "CLEAN" to 1), items("c1"))
    }

    @Test
    fun `가게가 없거나 문을 닫았으면 404 PLACE_RESTAURANT_NOT_FOUND`() {
        jdbc.sql("UPDATE restaurant SET is_active = false WHERE id = :id").param("id", ids.getValue("n4")).update()

        listOf(tags(999_999), tags(ids.getValue("n4"))).forEach {
            assertEquals(404, it.status)
            assertEquals("PLACE_RESTAURANT_NOT_FOUND", json(it)["result"]["errorCode"].asString())
        }
    }

    @Test
    fun `버튼 유무만 다른 리뷰면 추천 결과가 같다`() {
        // 7은 버튼을 고르고 8은 고르지 않는다. 별점·가게는 같다
        review(7, "c1", """{"rating":5,"tags":["SOLO","GROUP","VALUE","WAITING","CLEAN"]}""")
        review(7, "n1", """{"rating":1,"tags":["WAITING"]}""")
        review(8, "c1", """{"rating":5}""")
        review(8, "n1", """{"rating":1}""")

        val tagged = recommend(7)
        assertEquals(tagged, recommend(8))
        assertTrue(tagged.isNotEmpty())
    }
}
