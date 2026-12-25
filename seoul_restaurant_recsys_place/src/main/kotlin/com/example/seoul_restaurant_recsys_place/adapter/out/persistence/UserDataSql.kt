package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.DeletedUserException
import org.springframework.jdbc.core.simple.JdbcClient

// 유저별 쓰기와 탈퇴 삭제가 같이 쓰는 유저 락. 호출자의 트랜잭션 안에서 다른 락보다 먼저 잡는다

/**
 * 유저별 쓰기의 첫 문장. 탈퇴한 유저면 [DeletedUserException].
 * 공유 락이라 쓰기끼리는 기다리지 않고, 탈퇴 삭제는 진행 중인 쓰기가 끝나기를 기다린다. 확인은 락을 얻은 뒤의 새 문장으로 한다.
 */
internal fun JdbcClient.requireNotDeleted(userId: Long) {
    lockUser(userId, "pg_advisory_xact_lock_shared")
    val deleted = sql("SELECT EXISTS (SELECT 1 FROM deleted_user WHERE user_id = :u)")
        .param("u", userId)
        .query(Boolean::class.java)
        .single()
    if (deleted) throw DeletedUserException()
}

internal fun JdbcClient.lockUserForDeletion(userId: Long) = lockUser(userId, "pg_advisory_xact_lock")

private fun JdbcClient.lockUser(userId: Long, lock: String) {
    sql("SELECT $lock(hashtext('user'), hashtext(CAST(:u AS text)))")
        .param("u", userId)
        .query { _, _ -> Unit }
        .single()
}

/** 리뷰 테이블에서 다시 집계한다. 언제 실행해도 같은 값이 되는 파생값. 음식점 행을 잠근 뒤 부른다. */
internal fun JdbcClient.refreshRestaurantStat(restaurantId: Long) {
    sql(
        """
        INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg, updated_at)
        SELECT :id, count(*), round(avg(rating), 2), now()
        FROM (SELECT DISTINCT ON (user_id) rating
                FROM review WHERE restaurant_id = :id
               ORDER BY user_id, visited_on DESC, id DESC) latest
        ON CONFLICT (restaurant_id) DO UPDATE
           SET review_count = EXCLUDED.review_count,
               rating_avg = EXCLUDED.rating_avg,
               updated_at = EXCLUDED.updated_at
        """.trimIndent()
    )
        .param("id", restaurantId)
        .update()
}

/** 그 사람·가게의 반영 별점 (가장 최근 방문의 별점, 같은 날이면 나중에 쓴 것). 일기가 없으면 null. idx_review_user_restaurant_visit 을 탄다. */
internal fun JdbcClient.effectiveRating(userId: Long, restaurantId: Long): Int? =
    sql(
        """
        SELECT rating FROM review
        WHERE user_id = :u AND restaurant_id = :r
        ORDER BY visited_on DESC, id DESC
        LIMIT 1
        """.trimIndent()
    )
        .param("u", userId)
        .param("r", restaurantId)
        .query(Int::class.java)
        .optional()
        .orElse(null)
