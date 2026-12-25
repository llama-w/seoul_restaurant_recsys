package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.Visibility
import java.time.LocalDate
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

/** review, review_tag 테이블 (V3, V7, V12). 내 일기를 간 날짜 최근순으로 읽고, 선택 버튼은 한 쿼리에서 모은다. */
@Repository
class MyReviewPersistenceAdapter(
    private val jdbc: JdbcClient,
) : MyReviewPort {

    // idx_review_user_visit (user_id, visited_on DESC, id DESC) 를 타고 커서 다음부터 읽는다. 폐업한 가게도 내 기록이라 거르지 않는다
    override fun findMine(userId: Long, cursor: ReviewCursor?, limit: Int): List<MyReviewItem> =
        jdbc.sql(
            """
            SELECT rv.id AS review_id,
                   rv.rating,
                   rv.content,
                   rv.visited_on,
                   rv.visibility,
                   rv.created_at,
                   COALESCE((SELECT string_agg(t.tag, ',') FROM review_tag t WHERE t.review_id = rv.id), '') AS tags,
                   r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address,
                   r.raw_category
            FROM review rv
            JOIN restaurant r ON r.id = rv.restaurant_id
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE rv.user_id = :u
              AND (CAST(:day AS date) IS NULL OR (rv.visited_on, rv.id) < (CAST(:day AS date), :cid))
            ORDER BY rv.visited_on DESC, rv.id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("u", userId)
            .param("day", cursor?.visitedOn)
            .param("cid", cursor?.id ?: 0L)
            .param("limit", limit)
            .query { rs, _ ->
                MyReviewItem(
                    reviewId = rs.getLong("review_id"),
                    rating = rs.getInt("rating"),
                    tags = parseTags(rs.getString("tags")),
                    createdAt = rs.getObject("created_at", java.time.OffsetDateTime::class.java).toInstant(),
                    content = rs.getString("content"),
                    visitedOn = rs.getObject("visited_on", LocalDate::class.java),
                    visibility = Visibility.valueOf(rs.getString("visibility")),
                    place = PlaceSummary(
                        id = rs.getLong("id"),
                        name = rs.getString("name"),
                        category = rs.getString("category_code"),
                        lat = rs.getDouble("lat"),
                        lng = rs.getDouble("lng"),
                        reviewCount = rs.getInt("review_count"),
                        ratingAvg = rs.getBigDecimal("rating_avg")?.toDouble(),
                        roadAddress = rs.getString("road_address"),
                        rawCategory = rs.getString("raw_category"),
                    ),
                )
            }
            .list()

    override fun countPlaces(userId: Long): Int =
        jdbc.sql("SELECT count(DISTINCT restaurant_id) FROM review WHERE user_id = :u")
            .param("u", userId)
            .query(Int::class.java)
            .single()

    // 버튼 순서(선언 순서)로 돌려준다. 모르는 코드는 건너뛴다
    private fun parseTags(joined: String): List<ReviewTag> {
        val codes = joined.split(',').filter { it.isNotEmpty() }.toSet()
        return ReviewTag.entries.filter { it.name in codes }
    }
}
