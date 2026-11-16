package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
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
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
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

        val review = adapter.create(userId = 42, restaurantId = restaurantId, rating = 4, content = "좋아요")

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

        listOf(5, 4, 2).forEachIndexed { i, rating -> adapter.create(userId = 100L + i, restaurantId = restaurantId, rating = rating, content = null) }

        assertEquals(3 to BigDecimal("3.67"), stat(restaurantId))
    }

    @Test
    fun `같은 유저의 두 번째 리뷰는 DuplicateReview이고 첫 번째 상태가 유지된다`() {
        val restaurantId = insertRestaurant("a")
        adapter.create(userId = 42, restaurantId = restaurantId, rating = 5, content = null)

        assertFailsWith<DuplicateReviewException> {
            adapter.create(userId = 42, restaurantId = restaurantId, rating = 1, content = null)
        }

        assertEquals(1, reviewCount())
        assertEquals(1 to BigDecimal("5.00"), stat(restaurantId))
    }

    @Test
    fun `폐업이나 없는 음식점은 RestaurantNotFound이고 아무 행도 생기지 않는다`() {
        val closed = insertRestaurant("closed", active = false)

        assertFailsWith<RestaurantNotFoundException> { adapter.create(userId = 42, restaurantId = closed, rating = 5, content = null) }
        assertFailsWith<RestaurantNotFoundException> { adapter.create(userId = 42, restaurantId = 999_999, rating = 5, content = null) }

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
                    adapter.create(userId = userId.toLong(), restaurantId = restaurantId, rating = 3, content = null)
                })
            }
            start.countDown()
            futures.forEach { it.get() }
        } finally {
            pool.shutdown()
        }

        assertEquals(10 to BigDecimal("3.00"), stat(restaurantId))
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
}
