package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewTagQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.ReviewWrite
import com.example.seoul_restaurant_recsys_place.domain.Visibility
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional

/**
 * 일기 쓰기·고치기·지우기(JPA)와 선택 버튼, restaurant_stat 재집계 upsert(SQL)를 메서드마다 한 트랜잭션으로 처리한다.
 * 같은 가게의 쓰기는 가게 행 잠금으로 직렬화하고, 잠근 뒤 반영 별점 전후를 읽는다.
 */
@Repository
class ReviewPersistenceAdapter(
    private val reviewRepository: ReviewJpaRepository,
    private val jdbc: JdbcClient,
) : ReviewWritePort, ReviewTagQueryPort {

    @Transactional
    override fun create(userId: Long, restaurantId: Long, review: NewReview): ReviewWrite {
        jdbc.requireNotDeleted(userId)
        val location = lockRestaurant(restaurantId, activeOnly = true)
        val before = jdbc.effectiveRating(userId, restaurantId)
        val saved = reviewRepository.saveAndFlush(
            ReviewEntity(restaurantId, userId, review.rating.toShort(), review.content, review.visitedOn, review.visibility.name)
        )
        insertTags(saved.id!!, review.tags)
        return finish(saved, review.tags, location, before)
    }

    @Transactional
    override fun update(userId: Long, reviewId: Long, patch: ReviewPatch): ReviewWrite {
        jdbc.requireNotDeleted(userId)
        val restaurantId = ownedRestaurantId(userId, reviewId)
        val location = lockRestaurant(restaurantId, activeOnly = false)
        val before = jdbc.effectiveRating(userId, restaurantId)
        val entity = reviewRepository.findById(reviewId).orElseThrow { ReviewNotFoundException(reviewId) }
        patch.rating?.let { entity.rating = it.toShort() }
        if (patch.contentGiven) entity.content = patch.content
        patch.visitedOn?.let { entity.visitedOn = it }
        patch.visibility?.let { entity.visibility = it.name }
        val saved = reviewRepository.saveAndFlush(entity)
        patch.tags?.let {
            jdbc.sql("DELETE FROM review_tag WHERE review_id = :id").param("id", reviewId).update()
            insertTags(reviewId, it)
        }
        return finish(saved, patch.tags ?: tagsOf(reviewId), location, before)
    }

    @Transactional
    override fun delete(userId: Long, reviewId: Long): ReviewWrite {
        jdbc.requireNotDeleted(userId)
        val restaurantId = ownedRestaurantId(userId, reviewId)
        val location = lockRestaurant(restaurantId, activeOnly = false)
        val before = jdbc.effectiveRating(userId, restaurantId)
        val entity = reviewRepository.findById(reviewId).orElseThrow { ReviewNotFoundException(reviewId) }
        val tags = tagsOf(reviewId)
        reviewRepository.delete(entity) // review_tag 는 ON DELETE CASCADE
        reviewRepository.flush()
        return finish(entity, tags, location, before)
    }

    /** 재집계하고 반영 별점 뒤 값을 읽어 결과를 만든다. 잠금은 이미 잡았다. */
    private fun finish(entity: ReviewEntity, tags: Set<ReviewTag>, location: Pair<Double, Double>, before: Int?): ReviewWrite {
        jdbc.refreshRestaurantStat(entity.restaurantId)
        val after = jdbc.effectiveRating(entity.userId, entity.restaurantId)
        val review = Review(
            entity.id!!, entity.restaurantId, entity.userId, entity.rating.toInt(), entity.content, entity.createdAt!!,
            location.first, location.second, entity.visitedOn, Visibility.valueOf(entity.visibility), tags.sortedBy { it.name },
        )
        return ReviewWrite(review, before, after)
    }

    /** 내 일기면 그 가게 id. 아니면(없거나 남의 것) ReviewNotFound. */
    private fun ownedRestaurantId(userId: Long, reviewId: Long): Long =
        jdbc.sql("SELECT restaurant_id FROM review WHERE id = :id AND user_id = :u")
            .param("id", reviewId)
            .param("u", userId)
            .query(Long::class.java)
            .optional()
            .orElseThrow { ReviewNotFoundException(reviewId) }

    private fun tagsOf(reviewId: Long): Set<ReviewTag> =
        jdbc.sql("SELECT tag FROM review_tag WHERE review_id = :id")
            .param("id", reviewId)
            .query { rs, _ -> ReviewTag.valueOf(rs.getString("tag")) }
            .set()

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
     * 음식점 행을 잠그고 좌표(lng, lat)를 돌려준다. 같은 음식점의 일기 쓰기를 직렬화해서 뒤따르는 재집계와 반영 별점 읽기가
     * 먼저 커밋된 일기를 모두 본다 (READ COMMITTED에서 동시 쓰기 시 집계 누락 방지). NO KEY UPDATE라 FK 확인(KEY SHARE)은 막지 않는다.
     * [activeOnly]면 폐업도 없음으로 본다 (새 일기는 영업 중인 가게에만 쓴다).
     */
    private fun lockRestaurant(restaurantId: Long, activeOnly: Boolean): Pair<Double, Double> {
        val row = jdbc.sql(
            "SELECT is_active, ST_X(geom) AS lng, ST_Y(geom) AS lat FROM restaurant WHERE id = :id FOR NO KEY UPDATE"
        )
            .param("id", restaurantId)
            .query { rs, _ -> Triple(rs.getBoolean("is_active"), rs.getDouble("lng"), rs.getDouble("lat")) }
            .optional()
            .orElse(null)
        if (row == null || (activeOnly && !row.first)) throw RestaurantNotFoundException(restaurantId)
        return row.second to row.third
    }
}
