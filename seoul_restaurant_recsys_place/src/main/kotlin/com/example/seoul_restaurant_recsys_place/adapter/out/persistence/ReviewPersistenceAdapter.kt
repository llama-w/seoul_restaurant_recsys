package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewTagQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import java.time.LocalDate
import org.hibernate.exception.ConstraintViolationException
import org.springframework.dao.DataIntegrityViolationException
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional

/** 리뷰 insert(JPA), 선택 버튼 insert와 restaurant_stat 재집계 upsert(SQL)를 한 트랜잭션으로 처리한다. */
@Repository
class ReviewPersistenceAdapter(
    private val reviewRepository: ReviewJpaRepository,
    private val jdbc: JdbcClient,
) : ReviewWritePort, ReviewTagQueryPort {

    @Transactional
    override fun create(userId: Long, restaurantId: Long, rating: Int, content: String?, tags: Set<ReviewTag>): Review {
        jdbc.requireNotDeleted(userId)
        val (lng, lat) = lockActiveRestaurant(restaurantId)
        val saved = try {
            reviewRepository.saveAndFlush(ReviewEntity(restaurantId, userId, rating.toShort(), content, LocalDate.now(VisitDates.ZONE), "PRIVATE"))
        } catch (e: DataIntegrityViolationException) {
            if (isDuplicate(e)) throw DuplicateReviewException(userId, restaurantId)
            throw e
        }
        insertTags(saved.id!!, tags)
        jdbc.refreshRestaurantStat(restaurantId)
        return Review(saved.id!!, saved.restaurantId, saved.userId, saved.rating.toInt(), saved.content, saved.createdAt!!, lng, lat)
    }

    override fun countTags(restaurantId: Long): Map<ReviewTag, Int> {
        val active = jdbc.sql("SELECT is_active FROM restaurant WHERE id = :id")
            .param("id", restaurantId)
            .query(Boolean::class.java)
            .optional()
            .orElse(false)
        if (!active) throw RestaurantNotFoundException(restaurantId)
        // 사람마다 가장 최근 일기 1개의 태그만 센다 (DISTINCT ON). review_tag 는 PK 로 붙인다
        return jdbc.sql(
            """
            SELECT t.tag, count(*) AS cnt
            FROM (SELECT DISTINCT ON (user_id) id
                    FROM review WHERE restaurant_id = :id
                   ORDER BY user_id, visited_on DESC, id DESC) latest
            JOIN review_tag t ON t.review_id = latest.id
            GROUP BY t.tag
            """.trimIndent()
        )
            .param("id", restaurantId)
            .query { rs, _ -> ReviewTag.valueOf(rs.getString("tag")) to rs.getInt("cnt") }
            .list()
            .toMap()
    }

    private fun insertTags(reviewId: Long, tags: Set<ReviewTag>) {
        tags.forEach { tag ->
            jdbc.sql("INSERT INTO review_tag (review_id, tag) VALUES (:id, :tag)")
                .param("id", reviewId)
                .param("tag", tag.name)
                .update()
        }
    }

    /**
     * 활성 음식점인지 확인하며 행을 잠그고 좌표(lng, lat)를 돌려준다. 같은 음식점의 리뷰 등록을 직렬화해서 뒤따르는 재집계가
     * 먼저 커밋된 리뷰를 모두 본다 (READ COMMITTED에서 동시 등록 시 집계 누락 방지).
     * NO KEY UPDATE라 다른 테이블의 FK 확인(KEY SHARE)은 막지 않는다.
     */
    private fun lockActiveRestaurant(restaurantId: Long): Pair<Double, Double> {
        val row = jdbc.sql(
            "SELECT is_active, ST_X(geom) AS lng, ST_Y(geom) AS lat FROM restaurant WHERE id = :id FOR NO KEY UPDATE"
        )
            .param("id", restaurantId)
            .query { rs, _ -> Triple(rs.getBoolean("is_active"), rs.getDouble("lng"), rs.getDouble("lat")) }
            .optional()
            .orElse(null)
        if (row == null || !row.first) throw RestaurantNotFoundException(restaurantId)
        return row.second to row.third
    }

    private fun isDuplicate(e: DataIntegrityViolationException): Boolean =
        generateSequence<Throwable>(e) { it.cause }
            .filterIsInstance<ConstraintViolationException>()
            .any { it.constraintName.equals(UNIQUE_USER_RESTAURANT, ignoreCase = true) }

    private companion object {
        const val UNIQUE_USER_RESTAURANT = "uq_review_user_restaurant"
    }
}
