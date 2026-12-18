package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

/** review, review_tag 테이블 (V3, V7). idx_review_user_created 로 최근 순, 선택 버튼은 한 쿼리에서 모은다. */
@Repository
class MyReviewPersistenceAdapter(
    private val jdbc: JdbcClient,
) : MyReviewPort {

    override fun findMine(userId: Long, limit: Int): List<MyReviewItem> =
        jdbc.sql(
            """
            SELECT rv.id AS review_id,
                   rv.rating,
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
              AND r.is_active
            ORDER BY rv.created_at DESC, rv.id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("u", userId)
            .param("limit", limit)
            .query { rs, _ ->
                MyReviewItem(
                    reviewId = rs.getLong("review_id"),
                    rating = rs.getInt("rating"),
                    tags = parseTags(rs.getString("tags")),
                    createdAt = rs.getObject("created_at", java.time.OffsetDateTime::class.java).toInstant(),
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

    // 버튼 순서(선언 순서)로 돌려준다. 모르는 코드는 건너뛴다
    private fun parseTags(joined: String): List<ReviewTag> {
        val codes = joined.split(',').filter { it.isNotEmpty() }.toSet()
        return ReviewTag.entries.filter { it.name in codes }
    }
}
