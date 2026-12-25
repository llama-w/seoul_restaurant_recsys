package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.application.port.out.StoredTaste
import com.example.seoul_restaurant_recsys_place.application.port.out.TasteSignals
import com.example.seoul_restaurant_recsys_place.domain.FoodPreference
import com.example.seoul_restaurant_recsys_place.domain.MyBookmark
import com.example.seoul_restaurant_recsys_place.domain.MyReview
import org.slf4j.LoggerFactory
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import java.sql.ResultSet

/** user_food_preference (text[] 두 개). 배열은 쉼표로 이은 문자열로 넘긴다 (음식 코드에 쉼표가 없다). */
@Repository
class FoodPreferencePersistenceAdapter(
    private val jdbc: JdbcClient,
) : FoodPreferencePort {

    private val log = LoggerFactory.getLogger(javaClass)

    override fun find(userId: Long): FoodPreference? =
        jdbc.sql("SELECT likes, dislikes FROM user_food_preference WHERE user_id = :id")
            .param("id", userId)
            .query { rs, _ -> preferenceOf(rs) }
            .optional()
            .orElse(null)

    @Transactional
    override fun save(userId: Long, preference: FoodPreference) {
        jdbc.requireNotDeleted(userId)
        jdbc.sql(
            """
            INSERT INTO user_food_preference (user_id, likes, dislikes, updated_at)
            VALUES (:id, string_to_array(CAST(:likes AS text), ','), string_to_array(CAST(:dislikes AS text), ','), now())
            ON CONFLICT (user_id) DO UPDATE
               SET likes = EXCLUDED.likes, dislikes = EXCLUDED.dislikes, updated_at = EXCLUDED.updated_at
            """.trimIndent()
        )
            .param("id", userId)
            .param("likes", preference.likes.joinToString(","))
            .param("dislikes", preference.dislikes.joinToString(","))
            .update()
    }

    // 추천마다 부르므로 한 번에 읽는다. 다녀온 가게를 upTo 곳까지만 센다 (idx_review_user_restaurant_visit)
    override fun findWithReviewCount(userId: Long, reviewCountUpTo: Int): StoredTaste = try {
        jdbc.sql(
            """
            SELECT p.likes,
                   p.dislikes,
                   (SELECT count(*) FROM (SELECT DISTINCT restaurant_id FROM review WHERE user_id = :id LIMIT :upTo) mine) AS review_count
            FROM (SELECT 1) one
            LEFT JOIN user_food_preference p ON p.user_id = :id
            """.trimIndent()
        )
            .param("id", userId)
            .param("upTo", reviewCountUpTo)
            .query { rs, _ -> StoredTaste(rs.getArray("likes")?.let { preferenceOf(rs) }, rs.getInt("review_count")) }
            .single()
    } catch (e: Exception) {
        warnReadFailed(e)
        throw e
    }

    // 추천마다 부른다. 내 일기는 가게마다 가장 최근 1개만 쓴다 (idx_review_user_restaurant_visit). 즐겨찾기는 PK (user_id, restaurant_id) 로 찾고
    // 가게는 PK 로 붙인다. 문 닫은 가게의 즐겨찾기도 취향에는 넣는다 (행은 남고 목록에서만 뺀다)
    override fun findTasteSignals(userId: Long): TasteSignals = try {
        val preference = find(userId)
        val reviews = jdbc.sql(
            """
            SELECT v.restaurant_id, r.raw_category, v.rating
            FROM (SELECT DISTINCT ON (restaurant_id) restaurant_id, rating
                    FROM review WHERE user_id = :id
                   ORDER BY restaurant_id, visited_on DESC, id DESC) v
            JOIN restaurant r ON r.id = v.restaurant_id
            """.trimIndent()
        )
            .param("id", userId)
            .query { rs, _ -> MyReview(rs.getLong("restaurant_id"), rs.getString("raw_category"), rs.getInt("rating")) }
            .list()
        val bookmarks = jdbc.sql(
            """
            SELECT b.restaurant_id, r.raw_category
            FROM bookmark b
            JOIN restaurant r ON r.id = b.restaurant_id
            WHERE b.user_id = :id
            """.trimIndent()
        )
            .param("id", userId)
            .query { rs, _ -> MyBookmark(rs.getLong("restaurant_id"), rs.getString("raw_category")) }
            .list()
        TasteSignals(preference, reviews, bookmarks)
    } catch (e: Exception) {
        warnReadFailed(e)
        throw e
    }

    private fun warnReadFailed(e: Exception) {
        log.atWarn()
            .setMessage("food preference read failed")
            .addKeyValue("reason", "${e.javaClass.simpleName}: ${e.message}")
            .log()
    }

    private fun preferenceOf(rs: ResultSet) = FoodPreference(codes(rs, "likes"), codes(rs, "dislikes"))

    @Suppress("UNCHECKED_CAST")
    private fun codes(rs: ResultSet, column: String): List<String> =
        (rs.getArray(column).array as Array<String>).toList()
}
