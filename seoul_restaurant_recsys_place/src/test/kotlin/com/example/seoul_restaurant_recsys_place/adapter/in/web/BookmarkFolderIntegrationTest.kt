package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.persistence.lockBookmarks
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.http.HttpMethod
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import org.springframework.transaction.PlatformTransactionManager
import org.springframework.transaction.support.TransactionTemplate
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** 즐겨찾기 폴더 API (spec/features/place-bookmark-folders.md). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class BookmarkFolderIntegrationTest {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var transactionManager: PlatformTransactionManager

    private val mapper = JsonMapper()
    private val ids = mutableMapOf<String, Long>()
    private val base = "/api/v1/places/bookmark-folders"

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE bookmark_folder, bookmark, review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        ids.clear()
        insert("c1", "CAFE")
        insert("k1", "KOREAN")
        insert("j1", "JAPANESE")
        insert("w1", "WESTERN")
    }

    private fun insert(name: String, category: String): Long {
        val id = jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom) " +
                "VALUES ('test', :n, :n, :c, ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326)) RETURNING id",
        ).param("n", name).param("c", category).query(Long::class.java).single()
        ids[name] = id
        return id
    }

    private fun id(name: String) = ids.getValue(name)

    private fun close(name: String) {
        jdbc.sql("UPDATE restaurant SET is_active = false WHERE id = :id").param("id", id(name)).update()
    }

    private fun call(method: HttpMethod, path: String, user: String? = "7", body: String? = null): MockHttpServletResponse {
        val request = MockMvcRequestBuilders.request(method, path)
        user?.let { request.header("X-User-Id", it) }
        body?.let { request.contentType(MediaType.APPLICATION_JSON).content(it) }
        return mockMvc.perform(request).andReturn().response
    }

    private fun create(body: String, user: String? = "7") = call(HttpMethod.POST, base, user, body)

    private fun folder(name: String, user: String = "7"): Long {
        val response = create("""{"name":"$name"}""", user)
        assertEquals(201, response.status)
        return result(response)["id"].asLong()
    }

    private fun add(folderId: Any, place: Any, user: String? = "7") = call(HttpMethod.PUT, "$base/$folderId/places/$place", user)

    private fun take(folderId: Any, place: Any, user: String? = "7") =
        call(HttpMethod.DELETE, "$base/$folderId/places/$place", user)

    private fun folders(user: String = "7"): List<JsonNode> = items(call(HttpMethod.GET, base, user))

    private fun placeNames(folderId: Long, user: String = "7") =
        items(call(HttpMethod.GET, "$base/$folderId/places", user)).map { it["name"].asString() }

    private fun folderIdsOf(place: String, user: String = "7"): List<Long> {
        val array = result(call(HttpMethod.GET, "/api/v1/places/${id(place)}/bookmark-folders", user))["folderIds"]
        return (0 until array.size()).map { array[it].asLong() }
    }

    private fun result(response: MockHttpServletResponse): JsonNode = mapper.readTree(response.contentAsString)["result"]

    private fun items(response: MockHttpServletResponse): List<JsonNode> {
        assertEquals(200, response.status)
        val items = result(response)["items"]
        return (0 until items.size()).map { items[it] }
    }

    private fun assertError(status: Int, errorCode: String, response: MockHttpServletResponse) {
        assertEquals(status, response.status, response.contentAsString)
        assertEquals(errorCode, result(response)["errorCode"].asString())
    }

    private fun bookmarked(user: Long = 7): Set<Long> =
        jdbc.sql("SELECT restaurant_id FROM bookmark WHERE user_id = :u").param("u", user)
            .query(Long::class.java).list().filterNotNull().toSet()

    // ---- 만들기, 바꾸기, 목록

    @Test
    fun `폴더를 만들면 201이고 기본은 PRIVATE 📁 이며 목록에 나온다`() {
        val response = create("""{"name":"부산 여행"}""")

        assertEquals(201, response.status)
        val folder = folders().single()
        assertEquals(result(response), folder)
        assertEquals(setOf("id", "name", "emoji", "visibility", "placeCount", "categories"), folder.propertyNames().toSet())
        assertEquals("부산 여행", folder["name"].asString())
        assertEquals("📁", folder["emoji"].asString())
        assertEquals("PRIVATE", folder["visibility"].asString())
        assertEquals(0, folder["placeCount"].asInt())
        assertEquals(0, folder["categories"].size())
    }

    @Test
    fun `같은 사람의 같은 이름은 409, 다른 사람은 된다`() {
        folder("부산")

        assertError(409, "PLACE_FOLDER_NAME_DUPLICATE", create("""{"name":" 부산 "}"""))
        assertEquals(201, create("""{"name":"부산"}""", "8").status)
        assertEquals(1, folders().size)
    }

    @Test
    fun `이름 21자, 빈 이름, 잘못된 visibility, 잘못된 본문은 400`() {
        listOf(
            """{"name":"${"가".repeat(21)}"}""",
            """{"name":""}""",
            """{}""",
            """{"name":1}""",
            """{"name":"a","visibility":"FRIENDS"}""",
            """{"name":"a","emoji":"ab"}""",
            "[]",
            "{",
        ).forEach { assertError(400, "PLACE_INVALID_FOLDER", create(it)) }
        assertEquals(0, folders().size)
    }

    @Test
    fun `50개면 더 못 만든다 409`() {
        (1..49).forEach { folder("f$it") }

        assertEquals(201, create("""{"name":"f50"}""").status)
        assertError(409, "PLACE_FOLDER_LIMIT", create("""{"name":"f51"}"""))
        assertEquals(50, folders().size)
    }

    // 다른 트랜잭션이 유저 lock 을 쥔 채 50번째를 넣는다. create 가 lock 을 안 잡으면 49개를 세고 바로 201 이 난다
    @Test
    fun `49개에서 동시에 만들면 하나만 성공한다`() {
        (1..49).forEach { folder("f$it") }
        val pool = Executors.newSingleThreadExecutor()

        val status = try {
            val waiting = TransactionTemplate(transactionManager).execute {
                jdbc.lockBookmarks(7)
                val future = pool.submit<Int> { create("""{"name":"g"}""").status }
                assertFailsWith<TimeoutException> { future.get(1, TimeUnit.SECONDS) }
                jdbc.sql("INSERT INTO bookmark_folder (user_id, name) VALUES (7, 'f50')").update()
                future
            }!!
            waiting.get(30, TimeUnit.SECONDS)
        } finally {
            pool.shutdownNow()
        }

        assertEquals(409, status)
        assertEquals(50, folders().size)
    }

    @Test
    fun `PATCH 는 보낸 값만 바꾸고 목록에 반영된다`() {
        val id = folder("부산")

        val response = call(HttpMethod.PATCH, "$base/$id", body = """{"visibility":"PUBLIC"}""")

        assertEquals(200, response.status)
        assertEquals("PUBLIC", folders().single()["visibility"].asString())
        assertEquals("부산", folders().single()["name"].asString())

        call(HttpMethod.PATCH, "$base/$id", body = """{"name":"제주","emoji":"🍊","visibility":null}""")

        val folder = folders().single()
        assertEquals(listOf("제주", "🍊", "PUBLIC"), listOf("name", "emoji", "visibility").map { folder[it].asString() })
    }

    @Test
    fun `PATCH 로 다른 폴더 이름을 쓰면 409, 잘못된 값은 400, 자기 이름은 200`() {
        folder("부산")
        val id = folder("제주")

        assertError(409, "PLACE_FOLDER_NAME_DUPLICATE", call(HttpMethod.PATCH, "$base/$id", body = """{"name":"부산"}"""))
        assertError(400, "PLACE_INVALID_FOLDER", call(HttpMethod.PATCH, "$base/$id", body = """{"visibility":"all"}"""))
        assertEquals(200, call(HttpMethod.PATCH, "$base/$id", body = """{"name":"제주"}""").status)
    }

    @Test
    fun `목록은 최근 수정 순이다`() {
        val a = folder("a")
        val b = folder("b")
        assertEquals(listOf("b", "a"), folders().map { it["name"].asString() })

        add(a, id("c1"))
        assertEquals(listOf("a", "b"), folders().map { it["name"].asString() })

        call(HttpMethod.PATCH, "$base/$b", body = """{"emoji":"🍜"}""")
        assertEquals(listOf("b", "a"), folders().map { it["name"].asString() })
    }

    @Test
    fun `목록의 가게 수와 업종은 영업 중인 가게만, 최근에 넣은 3곳까지`() {
        val folder = folder("a")
        listOf("c1", "k1", "j1", "w1").forEach { add(folder, id(it)) }
        close("w1")

        val item = folders().single()

        assertEquals(3, item["placeCount"].asInt())
        val categories = item["categories"]
        assertEquals(listOf("JAPANESE", "KOREAN", "CAFE"), (0 until categories.size()).map { categories[it].asString() })
    }

    // ---- 넣고 빼기, 저장(하트)과의 관계

    @Test
    fun `폴더에 넣으면 저장도 되고, 다시 넣어도 200이며 1번만 들어간다`() {
        val folder = folder("a")

        val first = add(folder, id("c1"))
        val again = add(folder, id("c1"))

        assertEquals(200, first.status)
        assertEquals(200, again.status)
        assertEquals(true, result(first)["inFolder"].asBoolean())
        assertEquals(setOf(id("c1")), bookmarked())
        assertEquals(listOf("c1"), placeNames(folder))
    }

    @Test
    fun `폴더 안 가게는 넣은 순 최근부터이고 즐겨찾기 목록과 같은 항목이다`() {
        val folder = folder("a")
        add(folder, id("c1"))
        add(folder, id("k1"))

        val items = items(call(HttpMethod.GET, "$base/$folder/places"))
        val bookmarks = items(call(HttpMethod.GET, "/api/v1/places/bookmarks"))

        assertEquals(listOf("k1", "c1"), items.map { it["name"].asString() })
        assertEquals(bookmarks.toSet(), items.toSet())
    }

    @Test
    fun `문 닫은 가게는 폴더 안 목록에서 뺀다`() {
        val folder = folder("a")
        add(folder, id("c1"))
        add(folder, id("k1"))
        close("c1")

        assertEquals(listOf("k1"), placeNames(folder))
        assertEquals(200, take(folder, id("c1")).status)
    }

    @Test
    fun `없거나 문 닫은 가게를 넣으면 404 이고 아무것도 저장되지 않는다`() {
        val folder = folder("a")
        close("c1")

        assertError(404, "PLACE_RESTAURANT_NOT_FOUND", add(folder, 999_999))
        assertError(404, "PLACE_RESTAURANT_NOT_FOUND", add(folder, id("c1")))
        assertEquals(emptySet(), bookmarked())
        assertEquals(emptyList(), placeNames(folder))
    }

    @Test
    fun `하트를 끄면 모든 폴더에서 빠지고 남의 폴더는 그대로다`() {
        val a = folder("a")
        val b = folder("b")
        val other = folder("a", "8")
        add(a, id("c1"))
        add(a, id("k1"))
        add(b, id("c1"))
        add(other, id("c1"), "8")

        assertEquals(200, call(HttpMethod.DELETE, "/api/v1/places/${id("c1")}/bookmark").status)

        assertEquals(listOf("k1"), placeNames(a))
        assertEquals(emptyList(), placeNames(b))
        assertEquals(listOf("c1"), placeNames(other, "8"))
        assertEquals(emptyList(), folderIdsOf("c1"))
    }

    @Test
    fun `폴더를 지우거나 폴더에서 빼도 저장은 남는다`() {
        val a = folder("a")
        val b = folder("b")
        add(a, id("c1"))
        add(b, id("k1"))

        val deleted = call(HttpMethod.DELETE, "$base/$a")
        assertEquals(200, take(b, id("k1")).status)
        assertEquals(200, take(b, id("k1")).status)

        assertEquals(200, deleted.status)
        assertEquals(true, result(deleted)["deleted"].asBoolean())
        assertEquals(setOf(id("c1"), id("k1")), bookmarked())
        assertEquals(listOf("b"), folders().map { it["name"].asString() })
        assertEquals(emptyList(), placeNames(b))
        assertError(404, "PLACE_FOLDER_NOT_FOUND", call(HttpMethod.DELETE, "$base/$a"))
    }

    @Test
    fun `가게가 들어 있는 내 폴더 id 만 준다`() {
        val a = folder("a")
        val b = folder("b")
        folder("c")
        val other = folder("a", "8")
        add(a, id("c1"))
        add(b, id("c1"))
        add(other, id("c1"), "8")

        assertEquals(listOf(a, b).sorted(), folderIdsOf("c1").sorted())
        assertEquals(emptyList(), folderIdsOf("k1"))
    }

    // ---- 상한

    /** 가게 n 곳을 만들어 folderId 에 바로 넣는다 (API 를 500번 부르지 않는다). */
    private fun preload(folderId: Long, count: Int): List<Long> {
        val created = (1..count).map { insert("bulk$it", "CAFE") }
        jdbc.sql("INSERT INTO bookmark_folder_item (folder_id, restaurant_id) SELECT :f, unnest(CAST(:ids AS bigint[]))")
            .param("f", folderId).param("ids", created.toTypedArray()).update()
        return created
    }

    @Test
    fun `폴더에 500곳이면 새 가게는 409, 이미 넣은 가게는 200`() {
        val folder = folder("a")
        val saved = preload(folder, 500)

        assertError(409, "PLACE_FOLDER_PLACE_LIMIT", add(folder, id("c1")))
        assertEquals(200, add(folder, saved.first()).status)
        assertEquals(false, id("c1") in bookmarked())
    }

    @Test
    fun `저장이 500곳이면 새 가게를 폴더에 넣을 때 409 PLACE_BOOKMARK_LIMIT`() {
        val folder = folder("a")
        val saved = (1..500).map { insert("bulk$it", "CAFE") }
        jdbc.sql("INSERT INTO bookmark (user_id, restaurant_id) SELECT 7, unnest(CAST(:ids AS bigint[]))")
            .param("ids", saved.toTypedArray()).update()

        assertError(409, "PLACE_BOOKMARK_LIMIT", add(folder, id("c1")))
        assertEquals(200, add(folder, saved.first()).status)
        assertEquals(listOf("bulk1"), placeNames(folder))
    }

    // ---- 인증, 남의 폴더, 형식

    @Test
    fun `남의 폴더는 공개여도 404 이고 바뀌지 않는다`() {
        val id = result(create("""{"name":"a","visibility":"PUBLIC"}""", "8"))["id"].asLong()
        add(id, id("c1"), "8")

        listOf(
            call(HttpMethod.PATCH, "$base/$id", body = """{"name":"b"}"""),
            call(HttpMethod.DELETE, "$base/$id"),
            call(HttpMethod.GET, "$base/$id/places"),
            add(id, id("k1")),
            take(id, id("c1")),
            add(999_999, id("k1")),
        ).forEach { assertError(404, "PLACE_FOLDER_NOT_FOUND", it) }

        assertEquals(emptyList(), folders())
        assertEquals(emptySet(), bookmarked())
        assertEquals("a", folders("8").single()["name"].asString())
        assertEquals(listOf("c1"), placeNames(id, "8"))
    }

    @Test
    fun `X-User-Id 가 없으면 여덟 API 모두 401`() {
        val id = folder("a")

        listOf(
            call(HttpMethod.GET, base, null),
            create("""{"name":"b"}""", null),
            call(HttpMethod.PATCH, "$base/$id", null, """{"name":"b"}"""),
            call(HttpMethod.DELETE, "$base/$id", null),
            call(HttpMethod.GET, "$base/$id/places", null),
            add(id, id("c1"), null),
            take(id, id("c1"), null),
            call(HttpMethod.GET, "/api/v1/places/${id("c1")}/bookmark-folders", null),
        ).forEach { assertError(401, "PLACE_AUTH_REQUIRED", it) }
    }

    @Test
    fun `경로 id 가 양의 정수가 아니면 400`() {
        assertError(400, "PLACE_INVALID_FOLDER_ID", call(HttpMethod.DELETE, "$base/abc"))
        assertError(400, "PLACE_INVALID_FOLDER_ID", add("0", id("c1")))
        assertError(400, "PLACE_INVALID_RESTAURANT_ID", add(folder("a"), "abc"))
        assertError(400, "PLACE_INVALID_RESTAURANT_ID", call(HttpMethod.GET, "/api/v1/places/abc/bookmark-folders"))
    }
}
