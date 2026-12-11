package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

@Repository
class PlacePersistenceAdapter(
    private val jdbc: JdbcClient,
) : PlaceQueryPort {

    override fun categoryExists(code: String): Boolean =
        jdbc.sql("SELECT EXISTS (SELECT 1 FROM category WHERE code = :code)")
            .param("code", code)
            .query(Boolean::class.java)
            .single()

    // `&&`로 GiST 인덱스를 타는 bbox 후보 검색 후 인기순 정렬. 경계선 위의 점도 포함된다.
    override fun findActiveInBbox(bbox: BoundingBox, categoryCode: String?, limit: Int): List<PlaceSummary> =
        jdbc.sql(
            """
            SELECT r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address
            FROM restaurant r
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE r.is_active
              AND r.geom && ST_MakeEnvelope(:minLng, :minLat, :maxLng, :maxLat, 4326)
              AND (CAST(:category AS varchar) IS NULL OR r.category_code = :category)
            ORDER BY COALESCE(s.review_count, 0) DESC, r.id ASC
            LIMIT :limit
            """.trimIndent()
        )
            .param("minLng", bbox.minLng)
            .param("minLat", bbox.minLat)
            .param("maxLng", bbox.maxLng)
            .param("maxLat", bbox.maxLat)
            .param("category", categoryCode)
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
                )
            }
            .list()
}
