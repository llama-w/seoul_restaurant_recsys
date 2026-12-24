package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.adapter.out.cache.RedisTileCacheAdapter
import com.example.seoul_restaurant_recsys_place.adapter.out.persistence.UserDataPersistenceAdapter
import com.example.seoul_restaurant_recsys_place.adapter.out.persistence.requireNotDeleted
import com.example.seoul_restaurant_recsys_place.application.port.`in`.DeleteUserDataUseCase
import com.example.seoul_restaurant_recsys_place.domain.Tile
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.http.HttpMethod
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.mock.web.MockHttpServletResponse
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders
import org.springframework.transaction.support.TransactionTemplate
import java.math.BigDecimal
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 회원 탈퇴의 place 쪽 삭제와 탈퇴 뒤 쓰기 차단 (spec/features/auth-account-deletion.md). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class UserDeletionIntegrationTest {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var deletion: DeleteUserDataUseCase

    @Autowired
    lateinit var adapter: UserDataPersistenceAdapter

    @Autowired
    lateinit var redis: StringRedisTemplate

    @Autowired
    lateinit var tx: TransactionTemplate

    private val a = 7L
    private val b = 8L
    private var shared = 0L
    private var onlyA = 0L

    @BeforeEach
    fun fixture() {
        clean()
        shared = place("shared")
        onlyA = place("onlyA")
    }

    // 묘비가 남으면 같은 DB 를 쓰는 다른 테스트의 유저 7이 막힌다
    @AfterEach
    fun clean() {
        jdbc.sql(
            "TRUNCATE deleted_user, user_food_preference, bookmark_folder, bookmark, review, restaurant_stat, restaurant RESTART IDENTITY CASCADE"
        ).update()
    }

    private fun place(name: String): Long =
        jdbc.sql(
            "INSERT INTO restaurant (source, source_id, name, category_code, geom) " +
                "VALUES ('test', :n, :n, 'CAFE', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326)) RETURNING id",
        ).param("n", name).query(Long::class.java).single()

    private fun call(method: HttpMethod, path: String, user: Long?, body: String? = null): MockHttpServletResponse {
        val request = MockMvcRequestBuilders.request(method, "/api/v1/places$path")
        user?.let { request.header("X-User-Id", it.toString()) }
        body?.let { request.contentType(MediaType.APPLICATION_JSON).content(it) }
        return mockMvc.perform(request).andReturn().response
    }

    private fun ok(method: HttpMethod, path: String, user: Long, body: String? = null) {
        val response = call(method, path, user, body)
        assertTrue(response.status in 200..201, "$method $path: ${response.status} ${response.contentAsString}")
    }

    private fun publicFolder(user: Long): Long {
        ok(HttpMethod.POST, "/bookmark-folders", user, """{"name":"공개","visibility":"PUBLIC"}""")
        val id = jdbc.sql("SELECT id FROM bookmark_folder WHERE user_id = :u").param("u", user).query(Long::class.java).single()
        ok(HttpMethod.PUT, "/bookmark-folders/$id/places/$shared", user)
        return id
    }

    private fun users(table: String): List<Long> =
        jdbc.sql("SELECT DISTINCT user_id FROM $table ORDER BY user_id").query(Long::class.java).list().filterNotNull()

    private fun count(table: String) = jdbc.sql("SELECT count(*) FROM $table").query(Int::class.java).single()

    private fun stat(id: Long): Pair<Int, BigDecimal?> =
        jdbc.sql("SELECT review_count, rating_avg FROM restaurant_stat WHERE restaurant_id = :id").param("id", id)
            .query { rs, _ -> rs.getInt("review_count") to rs.getBigDecimal("rating_avg") }.single()

    private val userTables =
        listOf("review", "bookmark", "bookmark_folder", "user_food_preference", "folder_like", "folder_report")

    @Test
    fun `탈퇴한 유저의 행만 모두 지우고 통계와 타일과 공개 리스트에 반영한다`() {
        val folderA = publicFolder(a)
        val folderB = publicFolder(b)
        for ((user, other) in listOf(a to folderB, b to folderA)) {
            ok(HttpMethod.PUT, "/preferences", user, """{"likes":["SUSHI"],"dislikes":[]}""")
            ok(HttpMethod.PUT, "/public-lists/$other/like", user)
            ok(HttpMethod.POST, "/public-lists/$other/report", user)
        }
        ok(HttpMethod.POST, "/$shared/reviews", a, """{"rating":1,"tags":["SOLO"]}""")
        ok(HttpMethod.POST, "/$shared/reviews", b, """{"rating":5}""")
        ok(HttpMethod.POST, "/$onlyA/reviews", a, """{"rating":3}""")
        val tileKey = RedisTileCacheAdapter.key(Tile.containing(127.0, 37.55, 15))
        redis.opsForValue().set(tileKey, "[]")

        deletion.delete(a)

        // A 의 폴더에 남긴 B 의 좋아요·신고는 폴더와 함께 사라진다
        assertEquals(
            listOf(listOf(b), listOf(b), listOf(b), listOf(b), emptyList(), emptyList()),
            userTables.map(::users),
        )
        assertEquals(0, count("review_tag"))
        assertEquals(1, count("bookmark_folder_item"))
        assertEquals(listOf(a), users("deleted_user"))
        assertEquals(1 to BigDecimal("5.00"), stat(shared))
        assertEquals(0 to null, stat(onlyA))
        assertNull(redis.opsForValue().get(tileKey))
        assertEquals(404, call(HttpMethod.GET, "/public-lists/$folderA", null).status)
        assertEquals(404, call(HttpMethod.GET, "/profiles/$a", null).status)
        assertEquals(200, call(HttpMethod.GET, "/public-lists/$folderB", null).status)

        deletion.delete(a) // 같은 이벤트가 다시 와도 결과가 같다

        assertEquals(listOf(a), users("deleted_user"))
        assertEquals(1 to BigDecimal("5.00"), stat(shared))
    }

    @Test
    fun `탈퇴한 유저의 쓰기는 모두 401이고 행이 생기지 않는다`() {
        val folderB = publicFolder(b)
        deletion.delete(a)
        val before = userTables.map(::count)

        listOf(
            call(HttpMethod.POST, "/$shared/reviews", a, """{"rating":5}"""),
            call(HttpMethod.PUT, "/$shared/bookmark", a),
            call(HttpMethod.DELETE, "/$shared/bookmark", a),
            call(HttpMethod.POST, "/bookmark-folders", a, """{"name":"새 폴더"}"""),
            call(HttpMethod.PATCH, "/bookmark-folders/$folderB", a, """{"name":"새 폴더"}"""),
            call(HttpMethod.DELETE, "/bookmark-folders/$folderB", a),
            call(HttpMethod.PUT, "/bookmark-folders/$folderB/places/$shared", a),
            call(HttpMethod.DELETE, "/bookmark-folders/$folderB/places/$shared", a),
            call(HttpMethod.PUT, "/preferences", a, """{"likes":["SUSHI"],"dislikes":[]}"""),
            call(HttpMethod.PUT, "/public-lists/$folderB/like", a),
            call(HttpMethod.DELETE, "/public-lists/$folderB/like", a),
            call(HttpMethod.POST, "/public-lists/$folderB/report", a),
        ).forEachIndexed { i, response ->
            assertEquals(401, response.status, "#$i ${response.contentAsString}")
            assertTrue("PLACE_AUTH_REQUIRED" in response.contentAsString, "#$i")
        }

        assertEquals(before, userTables.map(::count))
        assertEquals(200, call(HttpMethod.GET, "/bookmark-folders", a).status)
    }

    @Test
    fun `진행 중인 쓰기가 있으면 삭제가 기다렸다가 그 행까지 지운다`() {
        lateinit var deleting: CompletableFuture<*>
        tx.executeWithoutResult {
            jdbc.requireNotDeleted(a)
            deleting = CompletableFuture.runAsync { adapter.deleteAll(a) }
            assertFailsWith<TimeoutException> { deleting.get(500, TimeUnit.MILLISECONDS) }
            jdbc.sql("INSERT INTO bookmark (user_id, restaurant_id) VALUES (:u, :r)").param("u", a).param("r", shared).update()
        }

        deleting.get(5, TimeUnit.SECONDS)

        assertEquals(emptyList(), users("bookmark"))
    }

    @Test
    fun `스트림에 이벤트가 오면 자동으로 지운다`() {
        ok(HttpMethod.POST, "/$shared/reviews", a, """{"rating":1}""")

        redis.opsForStream<String, String>().add(
            "auth.user-deleted",
            mapOf("payload" to """{"eventId":"0f8b2f5e-3c41-4a55-9d0e-6f1f0f6f7a11","occurredAt":"2026-12-24T01:00:00Z","userId":$a}"""),
        )

        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (users("review").isNotEmpty() && System.nanoTime() < deadline) Thread.sleep(100)
        assertEquals(emptyList(), users("review"))
    }
}
