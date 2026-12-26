package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceDetailPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.Menu
import com.example.seoul_restaurant_recsys_place.domain.MenuSource
import com.example.seoul_restaurant_recsys_place.domain.PlaceDetail
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

@Repository
class PlaceDetailPersistenceAdapter(
    private val jdbc: JdbcClient,
) : PlaceDetailPort {

    override fun find(restaurantId: Long, menuLimit: Int): PlaceDetail {
        val place = jdbc.sql(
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
            FROM restaurant r
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE r.id = :id
              AND r.is_active
            """.trimIndent()
        )
            .param("id", restaurantId)
            .query { rs, _ -> rs.toPlaceSummary() }
            .optional()
            .orElseThrow { RestaurantNotFoundException(restaurantId) }

        val source = MenuSource.SEOUL_TOURISM_2022
        val menus = jdbc.sql(
            """
            SELECT name, price
            FROM restaurant_menu
            WHERE restaurant_id = :id
              AND source = :source
            ORDER BY position
            LIMIT :limit
            """.trimIndent()
        )
            .param("id", restaurantId)
            .param("source", source.code)
            .param("limit", menuLimit)
            .query { rs, _ -> Menu(rs.getString("name"), rs.getObject("price", Int::class.javaObjectType)) }
            .list()
        return PlaceDetail(place, menus, source.takeIf { menus.isNotEmpty() })
    }
}
