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
import org.springframework.test.web.servlet.delete
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.put
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 즐겨찾기 API와 추천 반영 (spec/features/place-bookmarks.md). 기본 engine=taste. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class BookmarkIntegrationTest {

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

    // 가운데 (127.0, 37.55)
    private val bbox = "126.95,37.52,127.05,37.58"
    private val ids = mutableMapOf<String, Long>()

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE bookmark, review, restaurant_stat, restaurant, user_food_preference RESTART IDENTITY CASCADE").update()
        ids.clear()
        // 카페 c1..c5 (리뷰 10건 평균 5점), 국수 n1..n3 (리뷰 없음): 번호가 클수록 가운데에서 동쪽으로 멀다
        (1..5).forEach { insert("c$it", "CAFE", "I21201", it, reviews = 10) }
        (1..3).forEach { insert("n$it", "KOREAN", "I20105", it) }
    }

    private fun insert(name: String, category: String, raw: String, step: Int, reviews: Int = 0, active: Boolean = true): Long {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active) " +
                "VALUES ('test', :n, :n, :c, :raw, ST_SetSRID(ST_MakePoint(:lng, 37.55), 4326), :active) RETURNING id",
        ).param("n", name).param("c", category).param("raw", raw).param("lng", 127.0 + step * 0.001).param("active", active)
            .query(Long::class.java).single()
        if (reviews > 0) {
            jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, :c, 5.0)")
                .param("id", id).param("c", reviews).update()
        }
        ids[name] = id
        return id
    }

    private fun put(user: String?, id: Any): MockHttpServletResponse =
        mockMvc.put("/api/v1/places/$id/bookmark") { user?.let { header("X-User-Id", it) } }.andReturn().response

    private fun delete(user: String?, id: Any): MockHttpServletResponse =
        mockMvc.delete("/api/v1/places/$id/bookmark") { user?.let { header("X-User-Id", it) } }.andReturn().response

    private fun list(user: String?): MockHttpServletResponse =
        mockMvc.get("/api/v1/places/bookmarks") { user?.let { header("X-User-Id", it) } }.andReturn().response

    private fun json(response: MockHttpServletResponse): JsonNode = mapper.readTree(response.contentAsString)

    private fun names(response: MockHttpServletResponse): List<String> {
        val items = json(response)["result"]["items"]
        return (0 until items.size()).map { items[it]["name"].asString() }
    }

    private fun rows(user: Long): Int =
        jdbc.sql("SELECT count(*) FROM bookmark WHERE user_id = :u").param("u", user).query(Int::class.java).single()

    private fun errorCode(response: MockHttpServletResponse) = json(response)["result"]["errorCode"].asString()

    private fun recommend(user: String? = "7"): Pair<String, List<String>> {
        val response = mockMvc.get("/api/v1/places/recommend?bbox=$bbox&limit=20") { user?.let { header("X-User-Id", it) } }
            .andReturn().response
        assertEquals(200, response.status)
        val result = json(response)["result"]
        return result["strategy"].asString() to (0 until result["items"].size()).map { result["items"][it]["name"].asString() }
    }

    // ---- API

    @Test
    fun `저장하면 200, 다시 저장해도 200이고 1행`() {
        val first = put("7", ids.getValue("n1"))
        val again = put("7", ids.getValue("n1"))

        assertEquals(200, first.status)
        assertEquals(200, again.status)
        assertEquals(ids.getValue("n1"), json(first)["result"]["restaurantId"].asLong())
        assertEquals(true, json(first)["result"]["bookmarked"].asBoolean())
        assertEquals(1, rows(7))
    }

    @Test
    fun `해제하면 200 bookmarked false, 없어도 200`() {
        put("7", ids.getValue("n1"))

        val removed = delete("7", ids.getValue("n1"))
        val absent = delete("7", ids.getValue("n1"))

        assertEquals(200, removed.status)
        assertEquals(false, json(removed)["result"]["bookmarked"].asBoolean())
        assertEquals(200, absent.status)
        assertEquals(0, rows(7))
    }

    @Test
    fun `목록은 최근 저장 순이고 목록 항목과 같은 모양이며 내 것만 준다`() {
        put("7", ids.getValue("n2"))
        put("7", ids.getValue("c1"))
        put("7", ids.getValue("n1"))
        put("8", ids.getValue("c5"))

        val response = list("7")

        assertEquals(200, response.status)
        assertEquals(listOf("n1", "c1", "n2"), names(response))
        val item = json(response)["result"]["items"][1]
        assertEquals(
            setOf("id", "name", "category", "lat", "lng", "reviewCount", "ratingAvg", "roadAddress"),
            item.propertyNames().toSet(),
        )
        assertEquals(10, item["reviewCount"].asInt())
    }

    @Test
    fun `다시 저장해도 저장 시각은 처음 그대로다`() {
        put("7", ids.getValue("n1"))
        put("7", ids.getValue("n2"))
        put("7", ids.getValue("n1"))

        assertEquals(listOf("n2", "n1"), names(list("7")))
    }

    @Test
    fun `문 닫은 가게는 목록에서 빼되 행은 남고 해제는 된다`() {
        put("7", ids.getValue("n1"))
        put("7", ids.getValue("n2"))
        jdbc.sql("UPDATE restaurant SET is_active = false WHERE id = :id").param("id", ids.getValue("n1")).update()

        assertEquals(listOf("n2"), names(list("7")))
        assertEquals(2, rows(7))
        assertEquals(200, delete("7", ids.getValue("n1")).status)
        assertEquals(1, rows(7))
    }

    @Test
    fun `없거나 문 닫은 가게를 저장하면 404 PLACE_RESTAURANT_NOT_FOUND`() {
        val closed = insert("x1", "KOREAN", "I20105", 9, active = false)

        listOf(put("7", 999_999), put("7", closed)).forEach {
            assertEquals(404, it.status)
            assertEquals("PLACE_RESTAURANT_NOT_FOUND", errorCode(it))
        }
        assertEquals(0, rows(7))
    }

    @Test
    fun `X-User-Id가 없으면 셋 다 401 PLACE_AUTH_REQUIRED이고 아무것도 바뀌지 않는다`() {
        put("7", ids.getValue("n1"))

        listOf(put(null, ids.getValue("n2")), delete(null, ids.getValue("n1")), list(null)).forEach {
            assertEquals(401, it.status)
            assertEquals("PLACE_AUTH_REQUIRED", errorCode(it))
        }
        assertEquals(1, rows(7))
    }

    @Test
    fun `X-User-Id나 경로 id가 양의 정수가 아니면 400`() {
        assertEquals("PLACE_INVALID_USER_ID", errorCode(put("abc", ids.getValue("n1"))))
        assertEquals("PLACE_INVALID_RESTAURANT_ID", errorCode(put("7", "abc")))
        assertEquals("PLACE_INVALID_RESTAURANT_ID", errorCode(delete("7", "0")))
    }

    @Test
    fun `GET bookmarks는 가게 경로와 겹치지 않는다`() {
        val response = list("7")

        assertEquals(200, response.status)
        assertEquals(0, json(response)["result"]["items"].size())
        // bookmarks 를 가게 id 로 읽는 경로는 id 형식 오류다
        assertEquals("PLACE_INVALID_RESTAURANT_ID", errorCode(put("7", "bookmarks")))
    }

    // ---- 500곳 상한, 동시 요청

    /** 가게 n 곳을 만들어 user 가 바로 저장한 것으로 넣는다 (API 를 500번 부르지 않는다). */
    private fun preload(user: Long, count: Int): List<Long> {
        val created = (1..count).map { insert("bulk$it", "CAFE", "I21201", 50) }
        jdbc.sql("INSERT INTO bookmark (user_id, restaurant_id) SELECT :u, unnest(CAST(:ids AS bigint[]))")
            .param("u", user).param("ids", created.toTypedArray()).update()
        return created
    }

    private fun <T> concurrently(n: Int, task: (Int) -> T): List<T> {
        val pool = Executors.newFixedThreadPool(n)
        val start = CountDownLatch(1)
        try {
            val futures = (0 until n).map { i -> pool.submit<T> { start.await(); task(i) } }
            start.countDown()
            return futures.map { it.get(30, TimeUnit.SECONDS) }
        } finally {
            pool.shutdownNow()
        }
    }

    @Test
    fun `500곳에서 하나 더면 409 PLACE_BOOKMARK_LIMIT, 이미 저장한 가게는 200`() {
        val saved = preload(7, 500)

        val more = put("7", ids.getValue("n1"))
        val again = put("7", saved.first())

        assertEquals(409, more.status)
        assertEquals("PLACE_BOOKMARK_LIMIT", errorCode(more))
        assertEquals(200, again.status)
        assertEquals(500, rows(7))
    }

    @Test
    fun `같은 가게에 동시 PUT 2번이면 둘 다 200이고 1행`() {
        val statuses = concurrently(2) { put("7", ids.getValue("n1")).status }

        assertEquals(listOf(200, 200), statuses)
        assertEquals(1, rows(7))
    }

    @Test
    fun `499곳에서 다른 가게 동시 PUT 여러 번이면 하나만 저장되고 500곳을 넘지 않는다`() {
        preload(7, 499)
        val targets = listOf("n1", "n2", "n3", "c1", "c2", "c3").map { ids.getValue(it) }

        val statuses = concurrently(targets.size) { put("7", targets[it]).status }

        assertEquals(1, statuses.count { it == 200 })
        assertEquals(targets.size - 1, statuses.count { it == 409 })
        assertEquals(500, rows(7))
    }

    // ---- 추천 반영

    @Test
    fun `취향 없는 유저가 국수집 하나를 즐겨찾기하면 다음 추천이 preference이고 국수집이 위로, 해제하면 popularity`() {
        val (before, beforeItems) = recommend()

        put("7", ids.getValue("n3"))
        val (saved, savedItems) = recommend()
        delete("7", ids.getValue("n3"))
        val (removed, removedItems) = recommend()

        assertEquals("popularity", before)
        assertTrue(savedItems.take(2).all { it.startsWith("n") })
        assertEquals("preference", saved)
        assertEquals("popularity", removed)
        assertEquals(beforeItems, removedItems)
    }

    @Test
    fun `즐겨찾기한 가게에 내 5점, 2점, 1점 리뷰가 있으면 리뷰만 있을 때와 같고 1점이면 그 가게는 나오지 않는다`() {
        fun review(user: Long, rating: Int) {
            jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on) VALUES (:r, :u, :rating, CURRENT_DATE)")
                .param("r", ids.getValue("n2")).param("u", user).param("rating", rating).update()
        }
        listOf(5 to 21L, 2 to 31L, 1 to 41L).forEach { (rating, reviewOnly) ->
            val both = reviewOnly + 1
            review(reviewOnly, rating)
            review(both, rating)
            put(both.toString(), ids.getValue("n2"))

            assertEquals(recommend(reviewOnly.toString()), recommend(both.toString()))
            assertEquals(rating != 1, "n2" in recommend(both.toString()).second)
        }
    }

    @Test
    fun `남의 즐겨찾기는 내 추천과 목록에 들어오지 않는다`() {
        put("8", ids.getValue("n3"))

        assertEquals("popularity", recommend("7").first)
        assertEquals(emptyList(), names(list("7")))
    }
}
