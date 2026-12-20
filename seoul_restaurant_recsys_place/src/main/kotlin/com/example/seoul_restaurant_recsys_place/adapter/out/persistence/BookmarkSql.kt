package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.Bookmarks
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.jdbc.core.simple.JdbcClient
import java.sql.ResultSet

// bookmark 와 bookmark_folder 어댑터가 같이 쓴다. 쓰기 함수는 호출자의 트랜잭션 안에서 부른다

/** 같은 유저의 저장·폴더 쓰기를 트랜잭션 끝까지 직렬화한다 (READ COMMITTED 에서 동시 저장이 둘 다 499를 세는 것을 막는다). */
internal fun JdbcClient.lockBookmarks(userId: Long) {
    sql("SELECT pg_advisory_xact_lock(hashtext('bookmark'), hashtext(CAST(:u AS text)))")
        .param("u", userId)
        .query { _, _ -> Unit }
        .single()
}

/** 저장(하트). 음식점이 없거나 폐업이면 RestaurantNotFoundException, 새 가게인데 상한이면 BookmarkLimitException. */
internal fun JdbcClient.saveBookmark(userId: Long, restaurantId: Long) {
    requireActiveRestaurant(restaurantId)
    lockBookmarks(userId)
    val (alreadySaved, savedCount) = sql(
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
    sql("INSERT INTO bookmark (user_id, restaurant_id) VALUES (:u, :r) ON CONFLICT DO NOTHING") // 이미 있으면 시각도 그대로
        .param("u", userId)
        .param("r", restaurantId)
        .update()
}

private fun JdbcClient.requireActiveRestaurant(restaurantId: Long) {
    val active = sql("SELECT is_active FROM restaurant WHERE id = :id")
        .param("id", restaurantId)
        .query(Boolean::class.java)
        .optional()
        .orElse(false)
    if (!active) throw RestaurantNotFoundException(restaurantId)
}

/** 폴더 안 영업 중 가게, 넣은 순 최근부터. 한 폴더는 500곳까지라 (folder_id, restaurant_id) PK 로 읽고 정렬한다. */
internal fun JdbcClient.activeFolderPlaces(folderId: Long): List<PlaceSummary> =
    sql(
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
        FROM bookmark_folder_item i
        JOIN restaurant r ON r.id = i.restaurant_id
        LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
        WHERE i.folder_id = :f
          AND r.is_active
        ORDER BY i.created_at DESC, i.restaurant_id DESC
        """.trimIndent()
    )
        .param("f", folderId)
        .query { rs, _ -> rs.toPlaceSummary() }
        .list()

/** 즐겨찾기 목록 조회 컬럼 → [PlaceSummary]. */
internal fun ResultSet.toPlaceSummary() = PlaceSummary(
    id = getLong("id"),
    name = getString("name"),
    category = getString("category_code"),
    lat = getDouble("lat"),
    lng = getDouble("lng"),
    reviewCount = getInt("review_count"),
    ratingAvg = getBigDecimal("rating_avg")?.toDouble(),
    roadAddress = getString("road_address"),
    rawCategory = getString("raw_category"),
)
