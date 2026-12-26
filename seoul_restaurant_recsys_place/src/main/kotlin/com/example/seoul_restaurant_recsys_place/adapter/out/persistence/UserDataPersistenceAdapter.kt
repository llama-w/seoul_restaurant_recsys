package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.UserDataPort
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional

/** 탈퇴한 유저의 데이터 삭제 (V10). 여러 테이블의 조건 삭제와 재집계라 SQL 로 한다. */
@Repository
class UserDataPersistenceAdapter(
    private val jdbc: JdbcClient,
) : UserDataPort {

    private companion object {
        /** user_id 로 지우는 테이블. review_tag, bookmark_folder_item 과 내 폴더가 받은 좋아요·신고는 FK CASCADE 가 지운다. */
        val TABLES = listOf("review", "folder_like", "folder_report", "bookmark_folder", "bookmark", "user_food_preference")
    }

    @Transactional
    override fun deleteAll(userId: Long): List<Pair<Double, Double>> {
        jdbc.lockUserForDeletion(userId)
        jdbc.sql("INSERT INTO deleted_user (user_id) VALUES (:u) ON CONFLICT DO NOTHING").param("u", userId).update()
        // 리뷰 등록과 같은 행 락으로 재집계를 직렬화한다. id 순으로 잠가 교착을 피한다
        val reviewed = jdbc.sql(
            """
            SELECT id, ST_X(geom) AS lng, ST_Y(geom) AS lat
            FROM restaurant
            WHERE id IN (SELECT restaurant_id FROM review WHERE user_id = :u)
            ORDER BY id
            FOR NO KEY UPDATE
            """.trimIndent()
        )
            .param("u", userId)
            .query { rs, _ -> rs.getLong("id") to (rs.getDouble("lng") to rs.getDouble("lat")) }
            .list()
        TABLES.forEach { jdbc.sql("DELETE FROM $it WHERE user_id = :u").param("u", userId).update() }
        reviewed.forEach { (restaurantId, _) -> jdbc.refreshRestaurantStat(restaurantId) }
        return reviewed.map { it.second }
    }
}
