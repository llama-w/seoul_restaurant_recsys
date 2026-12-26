package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.LatestDiary
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.ReviewCursor
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace
import java.sql.ResultSet
import java.time.LocalDate
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

/** review, review_tag 테이블 (V3, V7, V12). 내 일기를 간 날짜 최근순으로, 다녀온 가게를 최근 방문순으로 읽고, 선택 버튼은 한 쿼리에서 모은다. */
@Repository
class MyReviewPersistenceAdapter(
    private val jdbc: JdbcClient,
) : MyReviewPort {

    // 전체 목록은 idx_review_user_visit, 가게를 고르면 idx_review_user_restaurant_visit 로 커서 다음부터 읽는다. 폐업한 가게도 내 기록이라 거르지 않는다
    override fun findMine(userId: Long, restaurantId: Long?, cursor: ReviewCursor?, limit: Int): List<MyReviewItem> =
        jdbc.sql(
            """
            SELECT rv.id AS review_id,
                   rv.rating,
                   rv.content,
                   rv.visited_on,
                   rv.created_at,
                   COALESCE((SELECT string_agg(t.tag, ',') FROM review_tag t WHERE t.review_id = rv.id), '') AS tags,
                   $PLACE_COLUMNS
            FROM review rv
            JOIN restaurant r ON r.id = rv.restaurant_id
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE rv.user_id = :u
              AND (CAST(:rid AS bigint) IS NULL OR rv.restaurant_id = :rid)
              AND (CAST(:day AS date) IS NULL OR (rv.visited_on, rv.id) < (CAST(:day AS date), :cid))
            ORDER BY rv.visited_on DESC, rv.id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("u", userId)
            .param("rid", restaurantId)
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
                    place = placeSummary(rs),
                )
            }
            .list()

    // 가게마다 최근 일기 1편(DISTINCT ON)과 방문 수(창 함수는 DISTINCT 전에 센다)를 idx_review_user_restaurant_visit 로 읽고,
    // 바깥에서 최근 방문순으로 자른다. 태그는 잘라 낸 뒤의 일기만 모은다
    override fun findVisitedPlaces(userId: Long, limit: Int): List<VisitedPlace> =
        jdbc.sql(
            """
            SELECT l.review_id,
                   l.rating,
                   l.content,
                   l.visited_on,
                   l.visit_count,
                   COALESCE((SELECT string_agg(t.tag, ',') FROM review_tag t WHERE t.review_id = l.review_id), '') AS tags,
                   $PLACE_COLUMNS
            FROM (SELECT DISTINCT ON (rv.restaurant_id)
                         rv.id AS review_id,
                         rv.restaurant_id,
                         rv.rating,
                         rv.content,
                         rv.visited_on,
                         count(*) OVER (PARTITION BY rv.restaurant_id) AS visit_count
                    FROM review rv
                   WHERE rv.user_id = :u
                   ORDER BY rv.restaurant_id, rv.visited_on DESC, rv.id DESC) l
            JOIN restaurant r ON r.id = l.restaurant_id
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            ORDER BY l.visited_on DESC, l.review_id DESC
            LIMIT :limit
            """.trimIndent()
        )
            .param("u", userId)
            .param("limit", limit)
            .query { rs, _ ->
                VisitedPlace(
                    place = placeSummary(rs),
                    visitCount = rs.getInt("visit_count"),
                    latest = LatestDiary(
                        id = rs.getLong("review_id"),
                        visitedOn = rs.getObject("visited_on", LocalDate::class.java),
                        rating = rs.getInt("rating"),
                        content = rs.getString("content"),
                        tags = parseTags(rs.getString("tags")),
                    ),
                )
            }
            .list()

    override fun countPlaces(userId: Long): Int =
        jdbc.sql("SELECT count(DISTINCT restaurant_id) FROM review WHERE user_id = :u")
            .param("u", userId)
            .query(Int::class.java)
            .single()

    /** [PLACE_COLUMNS]로 읽은 가게 요약. */
    private fun placeSummary(rs: ResultSet) = PlaceSummary(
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

    // 버튼 순서(선언 순서)로 돌려준다. 모르는 코드는 건너뛴다
    private fun parseTags(joined: String): List<ReviewTag> {
        val codes = joined.split(',').filter { it.isNotEmpty() }.toSet()
        return ReviewTag.entries.filter { it.name in codes }
    }

    private companion object {
        /** restaurant r, restaurant_stat s 를 붙인 쿼리의 가게 열. */
        const val PLACE_COLUMNS =
            "r.id, r.name, r.category_code, ST_Y(r.geom) AS lat, ST_X(r.geom) AS lng, " +
                "COALESCE(s.review_count, 0) AS review_count, s.rating_avg, r.road_address, r.raw_category"
    }
}
