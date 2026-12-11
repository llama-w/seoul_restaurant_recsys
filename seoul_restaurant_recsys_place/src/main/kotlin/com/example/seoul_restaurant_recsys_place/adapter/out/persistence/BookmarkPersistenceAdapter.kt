package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.Bookmarks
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
        requireActiveRestaurant(restaurantId)
        lockUser(userId)
        val (alreadySaved, savedCount) = jdbc.sql(
            """
            SELECT EXISTS (SELECT 1 FROM bookmark WHERE user_id = :u AND restaurant_id = :r) AS saved,
                   (SELECT count(*) FROM bookmark WHERE user_id = :u) AS saved_count
            """.trimIndent()
        )
            .param("u", userId)
            .param("r", restaurantId)
            .query { rs, _ -> rs.getBoolean("saved") to rs.getInt("saved_count") }
            .single()
        Bookmarks.checkCanAdd(alreadySaved, savedCount)
        jdbc.sql("INSERT INTO bookmark (user_id, restaurant_id) VALUES (:u, :r) ON CONFLICT DO NOTHING") // 이미 있으면 시각도 그대로
            .param("u", userId)
            .param("r", restaurantId)
            .update()
    }

    override fun remove(userId: Long, restaurantId: Long) {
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
            .query { rs, _ ->
                PlaceSummary(
                    id = rs.getLong("id"),
                    name = rs.getString("name"),
                    category = rs.getString("category_code"),
                    lat = rs.getDouble("lat"),
                    lng = rs.getDouble("lng"),
                    reviewCount = rs.getInt("review_count"),
                    ratingAvg = rs.getBigDecimal("rating_avg")?.toDouble(),
                    roadAddress = rs.getString("road_address"),
                    rawCategory = rs.getString("raw_category"),
                )
            }
            .list()

    private fun requireActiveRestaurant(restaurantId: Long) {
        val active = jdbc.sql("SELECT is_active FROM restaurant WHERE id = :id")
            .param("id", restaurantId)
            .query(Boolean::class.java)
            .optional()
            .orElse(false)
        if (!active) throw RestaurantNotFoundException(restaurantId)
    }

    /** 같은 유저의 저장을 트랜잭션 끝까지 직렬화한다 (READ COMMITTED 에서 동시 저장이 둘 다 499를 세는 것을 막는다). */
    private fun lockUser(userId: Long) {
        jdbc.sql("SELECT pg_advisory_xact_lock(hashtext('bookmark'), hashtext(CAST(:u AS text)))")
            .param("u", userId)
            .query { _, _ -> Unit }
            .single()
    }
}
