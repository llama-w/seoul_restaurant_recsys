package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.GeneratedValue
import jakarta.persistence.GenerationType
import jakarta.persistence.Id
import jakarta.persistence.Table
import org.hibernate.annotations.Generated
import java.time.Instant
import java.time.LocalDate

@Entity
@Table(name = "review")
class ReviewEntity(
    @Column(name = "restaurant_id", nullable = false)
    val restaurantId: Long,

    @Column(name = "user_id", nullable = false)
    val userId: Long,

    @Column(nullable = false)
    val rating: Short,

    @Column(columnDefinition = "text")
    val content: String?,

    @Column(name = "visited_on", nullable = false)
    val visitedOn: LocalDate,

    @Column(nullable = false, length = 10)
    val visibility: String,
) {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null

    // DB 기본값 now()를 insert 후 다시 읽는다 (이벤트 occurredAt = created_at)
    @Generated
    @Column(name = "created_at", nullable = false, insertable = false, updatable = false)
    var createdAt: Instant? = null
}
