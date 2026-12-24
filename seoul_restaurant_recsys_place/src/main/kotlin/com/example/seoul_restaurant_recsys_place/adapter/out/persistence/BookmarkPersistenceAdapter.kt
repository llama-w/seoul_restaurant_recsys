package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkPort
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional

/** bookmark 테이블 (V6). 500곳 상한은 유저별 advisory lock 안에서 세고 넣는다. */
@Repository
class BookmarkPersistenceAdapter(
    private val jdbc: JdbcClient,
) : BookmarkPort {

    @Transactional
    override fun add(userId: Long, restaurantId: Long) {
        jdbc.requireNotDeleted(userId)
        jdbc.saveBookmark(userId, restaurantId)
    }

    /** 하트를 끄면 내 모든 폴더에서도 뺀다. */
    @Transactional
    override fun remove(userId: Long, restaurantId: Long) {
        jdbc.requireNotDeleted(userId)
        jdbc.lockBookmarks(userId)
        jdbc.sql(
            """
            WITH removed AS (
                DELETE FROM bookmark_folder_item i USING bookmark_folder f
                WHERE i.folder_id = f.id AND f.user_id = :u AND i.restaurant_id = :r
                RETURNING i.folder_id
            )
            UPDATE bookmark_folder SET updated_at = now() WHERE id IN (SELECT folder_id FROM removed)
            """.trimIndent()
        )
            .param("u", userId)
            .param("r", restaurantId)
            .update()
        jdbc.sql("DELETE FROM bookmark WHERE user_id = :u AND restaurant_id = :r")
            .param("u", userId)
            .param("r", restaurantId)
            .update()
    }

    // idx_bookmark_user_created 로 최근 순, 가게는 PK 로 붙인다
    override fun findActive(userId: Long, limit: Int): List<PlaceSummary> =
        jdbc.sql(
            """
            SELECT r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address,
                   r.raw_category
            FROM bookmark b
            JOIN restaurant r ON r.id = b.restaurant_id
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE b.user_id = :u
              AND r.is_active
            ORDER BY b.created_at DESC, b.restaurant_id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("u", userId)
            .param("limit", limit)
            .query { rs, _ -> rs.toPlaceSummary() }
            .list()
}
