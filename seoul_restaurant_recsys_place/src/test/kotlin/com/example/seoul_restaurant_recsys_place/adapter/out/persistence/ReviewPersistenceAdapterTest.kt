package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.DeletedUserException
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import java.time.LocalDate
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.core.env.Environment
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import java.math.BigDecimal
import java.util.concurrent.Callable
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull

@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class ReviewPersistenceAdapterTest {

    @Autowired
    lateinit var adapter: ReviewPersistenceAdapter

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var environment: Environment

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE review_tag, review, restaurant_stat, restaurant, deleted_user RESTART IDENTITY CASCADE").update()
    }

    private fun insertRestaurant(name: String, active: Boolean = true, lng: Double = 127.0, lat: Double = 37.55): Long =
        jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active)
            VALUES ('test', :name, :name, 'KOREAN', ST_SetSRID(ST_MakePoint(:lng, :lat), 4326), :active)
            RETURNING id
            """.trimIndent()
        )
            .param("name", name)
            .param("active", active)
            .param("lng", lng)
            .param("lat", lat)
            .query(Long::class.java)
            .single()

    private val today = LocalDate.of(2026, 12, 25)

    private fun write(
        userId: Long, restaurantId: Long, rating: Int, content: String? = null, tags: Set<ReviewTag> = emptySet(),
        visitedOn: String? = null,
    ) = adapter.create(userId, restaurantId, NewReview.of(rating, content, tags.map { it.name }, visitedOn, today = today)).review

    private fun patch(rating: Int? = null, contentGiven: Boolean = false, content: String? = null, tags: List<String>? = null, visitedOn: String? = null, visibility: String? = null) =
        ReviewPatch.of(rating, contentGiven, content, tags, visitedOn, visibility, today)

    private fun reviewCount(): Long = jdbc.sql("SELECT count(*) FROM review").query(Long::class.java).single()

    private fun stat(restaurantId: Long): Pair<Int, BigDecimal?>? =
        jdbc.sql("SELECT review_count, rating_avg FROM restaurant_stat WHERE restaurant_id = :id")
            .param("id", restaurantId)
            .query { rs, _ -> rs.getInt("review_count") to rs.getBigDecimal("rating_avg") }
            .optional()
            .orElse(null)

    @Test
    fun `활성 음식점에 등록하면 review 1행과 restaurant_stat (1, rating)`() {
        val restaurantId = insertRestaurant("a")

        val review = write(userId = 42, restaurantId = restaurantId, rating = 4, content = "좋아요")

        assertEquals(1, reviewCount())
        assertEquals(1 to BigDecimal("4.00"), stat(restaurantId))
        assertEquals(restaurantId, review.restaurantId)
        assertEquals(42, review.userId)
        assertEquals(4, review.rating)
        assertEquals("좋아요", review.content)
        assertNotNull(review.createdAt)
        // 음식점 좌표 (타일 캐시 무효화에 쓴다)
        assertEquals(127.0, review.lng, 1e-9)
        assertEquals(37.55, review.lat, 1e-9)
        val stored = jdbc.sql("SELECT id, created_at FROM review")
            .query { rs, _ -> rs.getLong("id") to rs.getTimestamp("created_at").toInstant() }
            .single()
        assertEquals(stored, review.id to review.createdAt)
    }

    @Test
    fun `다른 유저 3명이 5, 4, 2를 남기면 restaurant_stat은 (3, 3_67)`() {
        val restaurantId = insertRestaurant("a")

        listOf(5, 4, 2).forEachIndexed { i, rating -> write(userId = 100L + i, restaurantId = restaurantId, rating = rating, content = null) }

        assertEquals(3 to BigDecimal("3.67"), stat(restaurantId))
    }

    @Test
    fun `폐업이나 없는 음식점은 RestaurantNotFound이고 아무 행도 생기지 않는다`() {
        val closed = insertRestaurant("closed", active = false)

        assertFailsWith<RestaurantNotFoundException> { write(userId = 42, restaurantId = closed, rating = 5, content = null) }
        assertFailsWith<RestaurantNotFoundException> { write(userId = 42, restaurantId = 999_999, rating = 5, content = null) }

        assertEquals(0, reviewCount())
        assertNull(stat(closed))
    }

    @Test
    fun `서로 다른 유저 10명이 동시에 등록하면 review_count는 10`() {
        val restaurantId = insertRestaurant("a")
        val start = CountDownLatch(1)
        val pool = Executors.newFixedThreadPool(10)
        try {
            val futures = (1..10).map { userId ->
                pool.submit(Callable {
                    start.await()
                    write(userId = userId.toLong(), restaurantId = restaurantId, rating = 3, content = null)
                })
            }
            start.countDown()
            futures.forEach { it.get() }
        } finally {
            pool.shutdown()
        }

        assertEquals(10 to BigDecimal("3.00"), stat(restaurantId))
    }

    private fun tagRows(): List<Pair<Long, String>> =
        jdbc.sql("SELECT review_id, tag FROM review_tag ORDER BY review_id, tag")
            .query { rs, _ -> rs.getLong("review_id") to rs.getString("tag") }
            .list()

    @Test
    fun `버튼 2개와 함께 등록하면 review_tag 2행이 리뷰 id로 생긴다`() {
        val restaurantId = insertRestaurant("a")

        val review = write(42, restaurantId, 4, null, setOf(ReviewTag.SOLO, ReviewTag.VALUE))

        assertEquals(listOf(review.id to "SOLO", review.id to "VALUE"), tagRows())
    }

    @Test
    fun `버튼 없이 등록하면 review_tag 행이 없다`() {
        val restaurantId = insertRestaurant("a")

        write(42, restaurantId, 4, null, emptySet())

        assertEquals(emptyList(), tagRows())
        assertEquals(1, reviewCount())
    }

    @Test
    fun `리뷰를 지우면 버튼도 지워진다 (ON DELETE CASCADE)`() {
        val restaurantId = insertRestaurant("a")
        write(42, restaurantId, 5, null, setOf(ReviewTag.SOLO))

        jdbc.sql("DELETE FROM review").update()

        assertEquals(emptyList(), tagRows())
    }

    @Test
    fun `버튼별 개수는 그 가게 리뷰만 세고 없는 버튼은 싣지 않는다`() {
        val a = insertRestaurant("a")
        val b = insertRestaurant("b")
        write(1, a, 5, null, setOf(ReviewTag.SOLO, ReviewTag.CLEAN))
        write(2, a, 4, null, setOf(ReviewTag.SOLO))
        write(3, a, 3, null, emptySet())
        write(1, b, 5, null, setOf(ReviewTag.GROUP))

        assertEquals(mapOf(ReviewTag.SOLO to 2, ReviewTag.CLEAN to 1), adapter.countTags(a))
        assertEquals(emptyMap(), adapter.countTags(insertRestaurant("c")))
    }

    @Test
    fun `버튼 개수 조회는 없거나 폐업한 가게면 RestaurantNotFound`() {
        val closed = insertRestaurant("closed", active = false)

        assertFailsWith<RestaurantNotFoundException> { adapter.countTags(closed) }
        assertFailsWith<RestaurantNotFoundException> { adapter.countTags(999_999) }
    }

    @Test
    fun `ddl-auto는 validate이고 컨텍스트가 뜬다 (엔티티와 V3 일치)`() {
        assertEquals("validate", environment.getProperty("spring.jpa.hibernate.ddl-auto"))
    }

    @Test
    fun `리뷰 등록 후 bbox 조회에 reviewCount와 ratingAvg가 반영되고 인기순 위치가 바뀐다`() {
        val first = insertRestaurant("first")
        val second = insertRestaurant("second")
        val bboxUrl = "/api/v1/places?bbox=126.9,37.5,127.1,37.6"
        mockMvc.get(bboxUrl).andExpect { jsonPath("$.result.items[0].id") { value(first) } }

        mockMvc.post("/api/v1/places/$second/reviews") {
            header("X-User-Id", "42")
            contentType = MediaType.APPLICATION_JSON
            content = """{"rating":4}"""
        }.andExpect {
            status { isCreated() }
            jsonPath("$.result.restaurantId") { value(second) }
        }

        mockMvc.get(bboxUrl).andExpect {
            jsonPath("$.result.items[0].id") { value(second) }
            jsonPath("$.result.items[0].reviewCount") { value(1) }
            jsonPath("$.result.items[0].ratingAvg") { value(4.0) }
            jsonPath("$.result.items[1].id") { value(first) }
        }
    }

    @Test
    fun `같은 가게에 두 번째 일기를 쓸 수 있다`() {
        val restaurantId = insertRestaurant("a")
        write(42, restaurantId, 2, visitedOn = "2026-12-01")
        val second = adapter.create(42, restaurantId, NewReview.of(5, null, visitedOn = "2026-12-20", today = today))

        assertEquals(2, reviewCount())
        assertEquals(2 to 5, second.ratingBefore to second.ratingAfter)
        assertEquals(1 to BigDecimal("5.00"), stat(restaurantId))
    }

    @Test
    fun `옛 날짜 일기를 더하면 반영 별점은 그대로다`() {
        val restaurantId = insertRestaurant("a")
        write(42, restaurantId, 4, visitedOn = "2026-12-20")
        val older = adapter.create(42, restaurantId, NewReview.of(1, null, visitedOn = "2026-11-01", today = today))

        assertEquals(4 to 4, older.ratingBefore to older.ratingAfter)
    }

    @Test
    fun `고치기는 준 필드만 바꾼다`() {
        val restaurantId = insertRestaurant("a")
        val diary = write(42, restaurantId, 4, content = "좋아요", tags = setOf(ReviewTag.SOLO), visitedOn = "2026-12-01")

        val changed = adapter.update(42, diary.id, patch(rating = 2)).review

        assertEquals(2, changed.rating)
        assertEquals("좋아요", changed.content)
        assertEquals(listOf(ReviewTag.SOLO), changed.tags)
        assertEquals(LocalDate.of(2026, 12, 1), changed.visitedOn)
        assertEquals(1 to BigDecimal("2.00"), stat(restaurantId))
    }

    @Test
    fun `content null과 빈 tags는 지운다, 공개 여부도 바꾼다`() {
        val restaurantId = insertRestaurant("a")
        val diary = write(42, restaurantId, 4, content = "좋아요", tags = setOf(ReviewTag.SOLO))

        val changed = adapter.update(42, diary.id, patch(contentGiven = true, content = null, tags = emptyList(), visibility = "PUBLIC"))

        assertNull(changed.review.content)
        assertEquals(emptyList(), changed.review.tags)
        assertEquals("PUBLIC", changed.review.visibility.name)
        assertEquals(4 to 4, changed.ratingBefore to changed.ratingAfter)
        assertEquals(emptyList(), tagRows())
    }

    @Test
    fun `간 날짜만 고쳐도 반영 별점이 다른 일기로 넘어간다`() {
        val restaurantId = insertRestaurant("a")
        write(42, restaurantId, 2, visitedOn = "2026-12-01")
        val latest = write(42, restaurantId, 5, visitedOn = "2026-12-20")

        val moved = adapter.update(42, latest.id, patch(visitedOn = "2026-11-01"))

        assertEquals(5 to 2, moved.ratingBefore to moved.ratingAfter)
        assertEquals(1 to BigDecimal("2.00"), stat(restaurantId))
    }

    @Test
    fun `남의 일기나 없는 일기는 ReviewNotFound이고 행은 그대로다`() {
        val restaurantId = insertRestaurant("a")
        val diary = write(42, restaurantId, 4)

        assertFailsWith<ReviewNotFoundException> { adapter.update(7, diary.id, patch(rating = 1)) }
        assertFailsWith<ReviewNotFoundException> { adapter.delete(7, diary.id) }
        assertFailsWith<ReviewNotFoundException> { adapter.delete(42, 999_999) }
        assertEquals(4, jdbc.sql("SELECT rating FROM review WHERE id = :id").param("id", diary.id).query(Int::class.java).single())
    }

    @Test
    fun `지우면 집계에서 빠지고 두 번째 지우기는 ReviewNotFound`() {
        val restaurantId = insertRestaurant("a")
        val diary = write(42, restaurantId, 3, tags = setOf(ReviewTag.SOLO))

        val deleted = adapter.delete(42, diary.id)

        assertEquals(3 to null, deleted.ratingBefore to deleted.ratingAfter)
        assertEquals(0, reviewCount())
        assertEquals(0 to null, stat(restaurantId))
        assertFailsWith<ReviewNotFoundException> { adapter.delete(42, diary.id) }
    }

    @Test
    fun `탈퇴한 사람은 고치기와 지우기도 못한다`() {
        val restaurantId = insertRestaurant("a")
        val diary = write(42, restaurantId, 3)
        jdbc.sql("INSERT INTO deleted_user (user_id) VALUES (42)").update()

        assertFailsWith<DeletedUserException> { adapter.update(42, diary.id, patch(rating = 1)) }
        assertFailsWith<DeletedUserException> { adapter.delete(42, diary.id) }
    }

    @Test
    fun `동시에 쓰고 지워도 restaurant_stat은 review에서 다시 센 값과 같다`() {
        val restaurantId = insertRestaurant("a")
        val seeded = (1..10).map { write(it.toLong(), restaurantId, 3, visitedOn = "2026-12-01") }
        val pool = Executors.newFixedThreadPool(10)
        val start = CountDownLatch(1)
        val jobs = seeded.mapIndexed { i, diary ->
            Callable {
                start.await()
                if (i % 2 == 0) adapter.delete(diary.userId, diary.id) else write(diary.userId, restaurantId, 5, visitedOn = "2026-12-20")
            }
        }.map { pool.submit(it) }
        start.countDown()
        jobs.forEach { it.get() }
        pool.shutdown()

        val recount = jdbc.sql(
            """
            SELECT count(*), round(avg(rating), 2) FROM (
              SELECT DISTINCT ON (user_id) rating FROM review WHERE restaurant_id = :id ORDER BY user_id, visited_on DESC, id DESC) x
            """.trimIndent()
        ).param("id", restaurantId).query { rs, _ -> rs.getInt(1) to rs.getBigDecimal(2) }.single()
        assertEquals(recount, stat(restaurantId))
        assertEquals(5 to BigDecimal("5.00"), recount)
    }
}
