package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals

/** 다녀온 가게 쿼리 (spec/features/front-visit-diary.md "place API 추가"). */
@SpringBootTest
@Import(TestcontainersConfig::class)
class MyVisitedPlacesQueryTest {

    @Autowired
    lateinit var port: MyReviewPort

    @Autowired
    lateinit var jdbc: JdbcClient

    @BeforeEach
    fun clean() {
        jdbc.sql("TRUNCATE review_tag, review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
    }

    private fun restaurant(name: String, active: Boolean = true): Long =
        jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, raw_category, geom, is_active)
            VALUES ('test', :name, :name, 'KOREAN', 'I20105', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), :active)
            RETURNING id
            """.trimIndent()
        ).param("name", name).param("active", active).query(Long::class.java).single()

    private fun diary(user: Long, place: Long, day: String, rating: Int = 4, content: String? = null): Long =
        jdbc.sql(
            """
            INSERT INTO review (restaurant_id, user_id, rating, content, visited_on)
            VALUES (:p, :u, :r, :c, CAST(:d AS date)) RETURNING id
            """.trimIndent()
        ).param("p", place).param("u", user).param("r", rating).param("c", content).param("d", day)
            .query(Long::class.java).single()

    private fun visited(limit: Int = 1000) = port.findVisitedPlaces(7, limit)

    @Test
    fun `같은 가게 3편이면 항목 1개 visitCount 3 latest는 최근 날짜`() {
        val place = restaurant("a")
        diary(7, place, "2026-12-01", 2)
        val latest = diary(7, place, "2026-12-20", 5, "또 왔다")
        diary(7, place, "2026-12-10", 3)
        jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:id, 'SOLO')").param("id", latest).update()

        val found = visited().single()

        assertEquals(place, found.place.id)
        assertEquals("a", found.place.name)
        assertEquals(3, found.visitCount)
        assertEquals(latest, found.latest.id)
        assertEquals(LocalDate.of(2026, 12, 20), found.latest.visitedOn)
        assertEquals(5, found.latest.rating)
        assertEquals("또 왔다", found.latest.content)
        assertEquals(listOf(ReviewTag.SOLO), found.latest.tags)
    }

    @Test
    fun `같은 날이면 id 큰 편이 latest`() {
        val place = restaurant("a")
        diary(7, place, "2026-12-20", 2)
        val later = diary(7, place, "2026-12-20", 5)

        assertEquals(later, visited().single().latest.id)
    }

    @Test
    fun `순서는 latest visitedOn DESC id DESC`() {
        val (a, b, c) = listOf("a", "b", "c").map { restaurant(it) }
        diary(7, a, "2026-12-20")
        diary(7, b, "2026-12-01")
        diary(7, c, "2026-12-20")

        assertEquals(listOf(c, a, b), visited().map { it.place.id })
    }

    @Test
    fun `폐업 가게도 나온다`() {
        val closed = restaurant("closed", active = false)
        diary(7, closed, "2026-12-01")

        assertEquals(listOf(closed), visited().map { it.place.id })
    }

    @Test
    fun `남의 일기는 안 나온다`() {
        val (mine, others) = listOf("a", "b").map { restaurant(it) }
        diary(7, mine, "2026-12-01")
        diary(8, mine, "2026-12-20")
        diary(8, others, "2026-12-20")

        val found = visited()

        assertEquals(listOf(mine), found.map { it.place.id })
        assertEquals(1, found.single().visitCount)
        assertEquals(LocalDate.of(2026, 12, 1), found.single().latest.visitedOn)
    }

    @Test
    fun `다 지운 가게는 안 나온다`() {
        val place = restaurant("a")
        val diary = diary(7, place, "2026-12-01")
        jdbc.sql("DELETE FROM review WHERE id = :id").param("id", diary).update()

        assertEquals(emptyList(), visited())
    }

    @Test
    fun `limit 3이면 최근 3곳`() {
        val places = (1..5).map { restaurant("r$it") }
        places.forEachIndexed { i, place -> diary(7, place, "2026-12-%02d".format(i + 1)) }

        assertEquals(places.reversed().take(3), visited(limit = 3).map { it.place.id })
    }
}
