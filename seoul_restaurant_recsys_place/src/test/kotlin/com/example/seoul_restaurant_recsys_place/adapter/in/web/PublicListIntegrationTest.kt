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
import org.springframework.http.HttpMethod
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.context.DynamicPropertyRegistry
import org.springframework.test.context.DynamicPropertySource
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 공개 맛집 리스트 API (spec/features/place-public-lists.md). auth 는 스텁이다. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class PublicListIntegrationTest {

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

    private val lists = "/api/v1/places/public-lists"
    private val profiles = "/api/v1/places/profiles"
    private var restaurant = 0L

    @BeforeEach
    fun fixture() {
        authDown = false
        auth.requests.clear()
        jdbc.sql("TRUNCATE bookmark_folder, bookmark, review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        restaurant = place("c1", "CAFE")
    }

    private fun place(name: String, category: String): Long =
        jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom) " +
                "VALUES ('test', :n, :n, :c, ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326)) RETURNING id",
        ).param("n", name).param("c", category).query(Long::class.java).single()

    private fun close(restaurantId: Long) {
        jdbc.sql("UPDATE restaurant SET is_active = false WHERE id = :id").param("id", restaurantId).update()
    }

    /** [minute]은 만든 시각 (클수록 최신). */
    private fun folder(
        name: String,
        owner: Long = 7,
        minute: Int = 0,
        visibility: String = "PUBLIC",
        places: List<Long> = listOf(restaurant),
    ): Long {
        val id = jdbc.sql(
            "INSERT INTO bookmark_folder (user_id, name, visibility, created_at) " +
                "VALUES (:u, :n, :v, timestamptz '2026-12-01 00:00:00+00' + make_interval(mins => :m)) RETURNING id",
        ).param("u", owner).param("n", name).param("v", visibility).param("m", minute).query(Long::class.java).single()
        places.forEachIndexed { i, place ->
            jdbc.sql(
                "INSERT INTO bookmark_folder_item (folder_id, restaurant_id, created_at) " +
                    "VALUES (:f, :r, timestamptz '2026-12-01 00:00:00+00' + make_interval(secs => :s))",
            ).param("f", id).param("r", place).param("s", i).update()
        }
        return id
    }

    private fun likes(folderId: Long, count: Int, daysAgo: Int = 0) {
        jdbc.sql(
            "INSERT INTO folder_like (folder_id, user_id, created_at) " +
                "SELECT :f, 1000 + g, now() - make_interval(days => :d) FROM generate_series(1, :n) g",
        ).param("f", folderId).param("n", count).param("d", daysAgo).update()
    }

    private fun call(method: HttpMethod, path: String, user: String? = null, body: String? = null): MockHttpServletResponse {
        val request = MockMvcRequestBuilders.request(method, path)
        user?.let { request.header("X-User-Id", it) }
        body?.let { request.contentType(MediaType.APPLICATION_JSON).content(it) }
        return mockMvc.perform(request).andReturn().response
    }

    private fun ok(response: MockHttpServletResponse): JsonNode {
        assertEquals(200, response.status, response.contentAsString)
        return mapper.readTree(response.contentAsString)["result"]
    }

    private fun get(path: String, user: String? = null) = ok(call(HttpMethod.GET, path, user))

    private fun array(node: JsonNode) = (0 until node.size()).map { node[it] }

    private fun names(query: String = "") = array(get("$lists$query")["items"]).map { it["name"].asString() }

    private fun assertError(status: Int, errorCode: String, response: MockHttpServletResponse) {
        assertEquals(status, response.status, response.contentAsString)
        assertEquals(errorCode, mapper.readTree(response.contentAsString)["result"]["errorCode"].asString())
    }

    private fun like(folderId: Long, user: String? = "8") = call(HttpMethod.PUT, "$lists/$folderId/like", user)

    private fun unlike(folderId: Long, user: String? = "8") = call(HttpMethod.DELETE, "$lists/$folderId/like", user)

    private fun report(folderId: Long, user: String? = "8", body: String? = null) =
        call(HttpMethod.POST, "$lists/$folderId/report", user, body)

    // ---- 목록

    @Test
    fun `카드는 주인 닉네임, 영업 중 가게 수, 좋아요 수, 업종 3개를 준다`() {
        val places = listOf(restaurant, place("k1", "KOREAN"), place("j1", "JAPANESE"), place("w1", "WESTERN"))
        val closed = place("closed", "PUB")
        val id = folder("부산", places = places + closed)
        close(closed)
        likes(id, 2)

        val result = get(lists)

        assertTrue(result["nextCursor"].isNull)
        val card = array(result["items"]).single()
        assertEquals(
            setOf("folderId", "name", "emoji", "owner", "placeCount", "likeCount", "categories"),
            card.propertyNames().toSet(),
        )
        assertEquals(id, card["folderId"].asLong())
        assertEquals("📁", card["emoji"].asString())
        assertEquals(7, card["owner"]["userId"].asLong())
        assertEquals("유저7", card["owner"]["nickname"].asString())
        assertEquals(4, card["placeCount"].asInt())
        assertEquals(2, card["likeCount"].asInt())
        assertEquals(listOf("WESTERN", "JAPANESE", "KOREAN"), array(card["categories"]).map { it.asString() })
    }

    @Test
    fun `비공개, 가게 0곳, 문 닫은 가게만 있는 폴더는 둘러보기에 없다`() {
        val closed = place("closed", "PUB")
        folder("보임")
        folder("비공개", visibility = "PRIVATE")
        folder("빈", places = emptyList())
        folder("폐업", places = listOf(closed))
        close(closed)

        assertEquals(listOf("보임"), names())
        assertEquals(listOf("보임"), names("?sort=recent"))
    }

    @Test
    fun `인기순은 좋아요 많은 순이고 같으면 최신순, 최신순은 만든 시각 순`() {
        // 동률의 늦게 만든 폴더를 먼저 넣는다: id 순으로는 최신순이 나오지 않는다
        likes(folder("최신 1", minute = 3), 1)
        likes(folder("오래된 1", minute = 1), 1)
        likes(folder("둘", minute = 2), 2)
        folder("최신 0", minute = 4)

        assertEquals(listOf("둘", "최신 1", "오래된 1", "최신 0"), names())
        assertEquals(listOf("둘", "최신 1", "오래된 1", "최신 0"), names("?sort=popular"))
        assertEquals(listOf("최신 0", "최신 1", "둘", "오래된 1"), names("?sort=recent"))
    }

    @Test
    fun `20개씩이고 다음 쪽에서 겹치거나 빠지지 않는다`() {
        // 좋아요 수와 만든 시각이 겹치는 45개: 동률은 id 로 가른다
        val all = (1..45).map { n -> folder("f$n", owner = n.toLong(), minute = n / 4).also { likes(it, n % 3) } }

        listOf("popular", "recent").forEach { sort ->
            val seen = mutableListOf<Long>()
            val sizes = mutableListOf<Int>()
            var cursor: String? = null
            do {
                auth.requests.clear()
                val result = get("$lists?sort=$sort" + (cursor?.let { "&cursor=$it" } ?: ""))
                val items = array(result["items"])
                sizes += items.size
                seen += items.map { it["folderId"].asLong() }
                cursor = result["nextCursor"].takeUnless { it.isNull }?.asString()
                assertEquals(1, auth.requests.size) // 한 쪽의 닉네임은 한 번에
            } while (cursor != null)

            assertEquals(listOf(20, 20, 5), sizes, sort)
            assertEquals(all.toSet(), seen.toSet(), sort)
            assertEquals(45, seen.size, sort)
        }
    }

    @Test
    fun `sort 와 cursor 가 잘못되면 400`() {
        assertError(400, "PLACE_INVALID_SORT", call(HttpMethod.GET, "$lists?sort=hot"))
        assertError(400, "PLACE_INVALID_CURSOR", call(HttpMethod.GET, "$lists?cursor=abc"))
        assertError(400, "PLACE_INVALID_USER_ID", call(HttpMethod.GET, lists + "/1", "abc"))
        assertError(400, "PLACE_INVALID_FOLDER_ID", call(HttpMethod.GET, "$lists/abc"))
    }

    // ---- 상세, 비공개

    @Test
    fun `상세는 가게 목록과 liked, mine 을 준다`() {
        val k1 = place("k1", "KOREAN")
        val closed = place("closed", "PUB")
        val id = folder("부산", places = listOf(restaurant, k1, closed))
        close(closed)
        ok(like(id, "8"))

        val anonymous = get("$lists/$id")
        val liker = get("$lists/$id", "8")
        val owner = get("$lists/$id", "7")

        assertEquals(
            setOf("folderId", "name", "emoji", "owner", "likeCount", "liked", "mine", "places"),
            anonymous.propertyNames().toSet(),
        )
        assertEquals("유저7", anonymous["owner"]["nickname"].asString())
        assertEquals(listOf("k1", "c1"), array(anonymous["places"]).map { it["name"].asString() })
        assertEquals(1, anonymous["likeCount"].asInt())
        assertEquals(listOf(false, false), listOf("liked", "mine").map { anonymous[it].asBoolean() })
        assertEquals(listOf(true, false), listOf("liked", "mine").map { liker[it].asBoolean() })
        assertEquals(listOf(false, true), listOf("liked", "mine").map { owner[it].asBoolean() })
    }

    @Test
    fun `공개에서 비공개로 바꾸면 바로 404 이고 좋아요는 남아 다시 공개하면 돌아온다`() {
        val id = folder("부산")
        ok(like(id))
        fun visibility(value: String) =
            ok(call(HttpMethod.PATCH, "/api/v1/places/bookmark-folders/$id", "7", """{"visibility":"$value"}"""))

        visibility("PRIVATE")

        listOf(
            call(HttpMethod.GET, "$lists/$id"),
            call(HttpMethod.GET, "$lists/$id", "7"),
            like(id),
            unlike(id),
            report(id),
            like(999_999),
        ).forEach { assertError(404, "PLACE_LIST_NOT_FOUND", it) }
        assertError(404, "PLACE_PROFILE_NOT_FOUND", call(HttpMethod.GET, "$profiles/7"))
        assertEquals(emptyList(), names())

        visibility("PUBLIC")

        assertEquals(1, get("$lists/$id")["likeCount"].asInt())
    }

    // ---- 좋아요

    @Test
    fun `두 번 눌러도 좋아요는 1, 취소하면 0`() {
        val id = folder("부산")

        val first = ok(like(id))
        val again = ok(like(id))

        assertEquals(1, first["likeCount"].asInt())
        assertEquals(1, again["likeCount"].asInt())
        assertEquals(true, again["liked"].asBoolean())
        assertEquals(id, again["folderId"].asLong())

        val off = ok(unlike(id))
        val offAgain = ok(unlike(id))

        assertEquals(0, off["likeCount"].asInt())
        assertEquals(0, offAgain["likeCount"].asInt())
        assertEquals(false, offAgain["liked"].asBoolean())
    }

    @Test
    fun `내 리스트의 좋아요는 409, 로그인 없는 좋아요와 신고는 401`() {
        val id = folder("부산")

        assertError(409, "PLACE_OWN_LIST_LIKE", like(id, "7"))
        assertError(409, "PLACE_OWN_LIST_LIKE", unlike(id, "7"))
        listOf(like(id, null), unlike(id, null), report(id, null))
            .forEach { assertError(401, "PLACE_AUTH_REQUIRED", it) }
        assertEquals(0, get("$lists/$id")["likeCount"].asInt())
    }

    @Test
    fun `폴더를 지우면 좋아요와 신고도 지운다`() {
        val id = folder("부산")
        ok(like(id))
        ok(report(id))

        ok(call(HttpMethod.DELETE, "/api/v1/places/bookmark-folders/$id", "7"))

        listOf("folder_like", "folder_report").forEach {
            assertEquals(0, jdbc.sql("SELECT count(*) FROM $it").query(Int::class.java).single(), it)
        }
    }

    // ---- 신고

    @Test
    fun `서로 다른 3명이 신고하면 둘러보기와 프로필에서 빠지고 내 폴더에는 남는다`() {
        val id = folder("부산", minute = 1)
        folder("제주", minute = 2)

        ok(report(id, "8", """{"reason":" 광고 "}"""))
        ok(report(id, "8"))
        val second = ok(report(id, "9"))

        assertEquals(true, second["reported"].asBoolean())
        assertEquals(id, second["folderId"].asLong())
        assertEquals(listOf("제주", "부산"), names("?sort=recent"))
        assertEquals("광고", jdbc.sql("SELECT reason FROM folder_report WHERE user_id = 8").query(String::class.java).single())

        ok(report(id, "10"))

        assertEquals(listOf("제주"), names("?sort=recent"))
        assertEquals(listOf("제주"), array(get("$profiles/7")["lists"]).map { it["name"].asString() })
        ok(report(id, "10")) // 숨긴 뒤에 다시 불러도 같다
        val mine = array(get("/api/v1/places/bookmark-folders", "7")["items"]).map { it["name"].asString() }
        assertEquals(setOf("부산", "제주"), mine.toSet())
    }

    @Test
    fun `신고 사유가 길거나 본문이 객체가 아니면 400`() {
        val id = folder("부산")

        listOf("""{"reason":"${"가".repeat(201)}"}""", """{"reason":1}""", "[]", "{")
            .forEach { assertError(400, "PLACE_INVALID_REPORT", report(id, body = it)) }
    }

    // ---- 프로필

    private fun review(user: Long, restaurantId: Long, vararg tags: String) {
        val id = jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on) VALUES (:r, :u, 4, CURRENT_DATE) RETURNING id")
            .param("r", restaurantId).param("u", user).query(Long::class.java).single()
        tags.forEach { jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:id, :t)").param("id", id).param("t", it).update() }
    }

    @Test
    fun `프로필은 닉네임, 등급, 칭호, 좋아요, 공개 리스트만 준다`() {
        val a = folder("a", minute = 1)
        val b = folder("b", minute = 2)
        folder("비공개", visibility = "PRIVATE")
        folder("빈", places = emptyList())
        likes(a, 2)
        likes(b, 1)
        (1..5).forEach { review(7, place("r$it", "CAFE"), "SOLO") }

        val profile = get("$profiles/7")

        assertEquals(
            setOf("userId", "nickname", "level", "styleTitles", "popularTitles", "likeCount", "lists"),
            profile.propertyNames().toSet(),
        )
        assertEquals(7, profile["userId"].asLong())
        assertEquals("유저7", profile["nickname"].asString())
        assertEquals(3, profile["level"].asInt())
        assertEquals(listOf("SOLO", "CAFE"), array(profile["styleTitles"]).map { it.asString() })
        assertEquals(listOf("WEEKLY_TOP"), array(profile["popularTitles"]).map { it.asString() })
        assertEquals(3, profile["likeCount"].asInt())
        assertEquals(listOf("b", "a"), array(profile["lists"]).map { it["name"].asString() })
        assertError(404, "PLACE_PROFILE_NOT_FOUND", call(HttpMethod.GET, "$profiles/999"))
        assertError(400, "PLACE_INVALID_USER_ID", call(HttpMethod.GET, "$profiles/abc"))
    }

    private fun popularTitles(user: Long) = array(get("$profiles/$user")["popularTitles"]).map { it.asString() }

    @Test
    fun `모두의 미식가는 합계 50개부터`() {
        likes(folder("a"), 49, daysAgo = 30)
        assertEquals(emptyList(), popularTitles(7))

        likes(folder("b"), 1, daysAgo = 30)

        assertEquals(listOf("EVERYONES_GOURMET"), popularTitles(7))
    }

    @Test
    fun `이번 주 TOP 10 은 최근 7일 좋아요 3개 이상인 상위 10명`() {
        (1L..11L).forEach { likes(folder("f", owner = it), if (it == 11L) 3 else 4) }
        likes(folder("two", owner = 12), 2)
        likes(folder("old", owner = 13), 9, daysAgo = 8)

        assertEquals(listOf("WEEKLY_TOP"), popularTitles(1))
        assertEquals(listOf("WEEKLY_TOP"), popularTitles(10))
        listOf(11L, 12L, 13L).forEach { assertEquals(emptyList(), popularTitles(it), "user $it") }
    }

    // ---- auth 장애

    @Test
    fun `auth 가 죽어도 목록, 상세, 프로필은 200이고 이름은 맛집러`() {
        val id = folder("부산")
        authDown = true

        assertEquals("맛집러", array(get(lists)["items"]).single()["owner"]["nickname"].asString())
        assertEquals("맛집러", get("$lists/$id")["owner"]["nickname"].asString())
        assertEquals("맛집러", get("$profiles/7")["nickname"].asString())
    }
}
