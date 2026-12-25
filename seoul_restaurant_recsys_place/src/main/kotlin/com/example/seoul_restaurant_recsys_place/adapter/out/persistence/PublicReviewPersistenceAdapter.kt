package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.PublicReviewPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.PublicReview
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import java.time.LocalDate

/** 가게의 공개 일기. 부분 인덱스 idx_review_restaurant_public_visit (restaurant_id, visited_on DESC, id DESC) WHERE PUBLIC 을 탄다. */
@Repository
class PublicReviewPersistenceAdapter(
    private val jdbc: JdbcClient,
) : PublicReviewPort {

    override fun findPublic(restaurantId: Long, cursor: ReviewCursor?, limit: Int): List<PublicReview> {
        val active = jdbc.sql("SELECT is_active FROM restaurant WHERE id = :id")
            .param("id", restaurantId)
            .query(Boolean::class.java)
            .optional()
            .orElse(false)
        if (!active) throw RestaurantNotFoundException(restaurantId)
        return jdbc.sql(
            """
            SELECT rv.id, rv.user_id, rv.rating, rv.content, rv.visited_on,
                   COALESCE((SELECT string_agg(t.tag, ',') FROM review_tag t WHERE t.review_id = rv.id), '') AS tags
            FROM review rv
            WHERE rv.restaurant_id = :r
              AND rv.visibility = 'PUBLIC'
              AND (CAST(:day AS date) IS NULL OR (rv.visited_on, rv.id) < (CAST(:day AS date), :cid))
            ORDER BY rv.visited_on DESC, rv.id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("r", restaurantId)
            .param("day", cursor?.visitedOn)
            .param("cid", cursor?.id ?: 0L)
            .param("limit", limit)
            .query { rs, _ ->
                PublicReview(
                    id = rs.getLong("id"),
                    userId = rs.getLong("user_id"),
                    rating = rs.getInt("rating"),
                    content = rs.getString("content"),
                    tags = rs.getString("tags").split(',').filter { it.isNotEmpty() }.toSet().let { codes -> ReviewTag.entries.filter { it.name in codes } },
                    visitedOn = rs.getObject("visited_on", LocalDate::class.java),
                )
            }
            .list()
    }
}
