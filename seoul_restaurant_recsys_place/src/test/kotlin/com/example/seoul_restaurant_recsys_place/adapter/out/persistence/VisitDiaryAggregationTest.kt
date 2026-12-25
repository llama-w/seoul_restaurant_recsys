package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import java.math.BigDecimal
import kotlin.test.Test
import kotlin.test.assertEquals

/** 일기 집계: 사람마다 가장 최근 방문 1개 (visited_on DESC, id DESC). spec/features/place-visit-diary.md */
@SpringBootTest
@Import(TestcontainersConfig::class)
class VisitDiaryAggregationTest {

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var reviews: ReviewPersistenceAdapter

    @Autowired
    lateinit var tastes: FoodPreferencePersistenceAdapter

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE review_tag, review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
    }

    private fun restaurant(name: String, category: String = "한식"): Long =
        jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active)
            VALUES ('test', :name, :name, 'KOREAN', :category, ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true)
            RETURNING id
            """.trimIndent()
        ).param("name", name).param("category", category).query(Long::class.java).single()

    private fun diary(user: Long, place: Long, rating: Int, visitedOn: String, visibility: String = "PRIVATE", tags: List<String> = emptyList()): Long {
        val id = jdbc.sql(
            """
            INSERT INTO review (restaurant_id, user_id, rating, visited_on, visibility)
            VALUES (:p, :u, :r, CAST(:d AS date), :v) RETURNING id
            """.trimIndent()
        ).param("p", place).param("u", user).param("r", rating).param("d", visitedOn).param("v", visibility)
            .query(Long::class.java).single()
        tags.forEach { jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:id, :t)").param("id", id).param("t", it).update() }
        return id
    }

    private fun stat(place: Long): Pair<Int, BigDecimal?> {
        jdbc.refreshRestaurantStat(place)
        return jdbc.sql("SELECT review_count, rating_avg FROM restaurant_stat WHERE restaurant_id = :id")
            .param("id", place).query { rs, _ -> rs.getInt(1) to rs.getBigDecimal(2) }.single()
    }

    private fun delete(id: Long) = jdbc.sql("DELETE FROM review WHERE id = :id").param("id", id).update()

    @Test
    fun `가게 평균은 사람마다 가장 최근 방문 1개로 계산한다`() {
        val place = restaurant("a")
        diary(user = 1, place = place, rating = 2, visitedOn = "2026-12-01")
        val latest = diary(user = 1, place = place, rating = 5, visitedOn = "2026-12-20")
        val first = diary(user = 2, place = place, rating = 3, visitedOn = "2026-12-10")

        assertEquals(2 to BigDecimal("4.00"), stat(place))
        delete(latest)
        assertEquals(2 to BigDecimal("2.50"), stat(place))
        delete(first)
        assertEquals(1 to BigDecimal("2.00"), stat(place))
    }

    @Test
    fun `같은 날이면 id가 큰 일기가 반영 별점이다`() {
        val place = restaurant("a")
        diary(user = 1, place = place, rating = 2, visitedOn = "2026-12-20")
        diary(user = 1, place = place, rating = 4, visitedOn = "2026-12-20")

        assertEquals(4, jdbc.effectiveRating(1, place))
        assertEquals(null, jdbc.effectiveRating(2, place))
    }

    @Test
    fun `비공개 일기도 집계에 들어간다`() {
        val place = restaurant("a")
        diary(user = 1, place = place, rating = 5, visitedOn = "2026-12-20", visibility = "PRIVATE")

        assertEquals(1 to BigDecimal("5.00"), stat(place))
    }

    @Test
    fun `태그 집계는 사람마다 가장 최근 일기만 센다`() {
        val place = restaurant("a")
        diary(user = 1, place = place, rating = 4, visitedOn = "2026-12-01", tags = listOf("SOLO"))
        diary(user = 1, place = place, rating = 4, visitedOn = "2026-12-20", tags = listOf("GROUP"))

        assertEquals(mapOf(ReviewTag.GROUP to 1), reviews.countTags(place))
    }

    @Test
    fun `취향 신호는 가게마다 최근 일기 1개이고 리뷰 수는 가게 수다`() {
        val a = restaurant("a", "한식")
        val b = restaurant("b", "일식")
        diary(user = 1, place = a, rating = 2, visitedOn = "2026-11-01")
        diary(user = 1, place = a, rating = 3, visitedOn = "2026-11-02")
        diary(user = 1, place = a, rating = 5, visitedOn = "2026-12-01")
        diary(user = 1, place = b, rating = 4, visitedOn = "2026-12-02")

        val signals = tastes.findTasteSignals(1).reviews.associate { it.restaurantId to it.rating }
        assertEquals(mapOf(a to 5, b to 4), signals)
        assertEquals(2, tastes.findWithReviewCount(1, 10).reviewCount)
        assertEquals(1, tastes.findWithReviewCount(1, 1).reviewCount)
    }
}
