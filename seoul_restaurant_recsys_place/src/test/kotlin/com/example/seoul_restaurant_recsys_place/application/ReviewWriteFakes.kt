package com.example.seoul_restaurant_recsys_place.application

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.domain.NewReview
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import com.example.seoul_restaurant_recsys_place.domain.ReviewWrite
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.Visibility
import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged
import java.time.Duration
import java.time.Instant
import java.time.LocalDate

internal const val LNG = 126.9780
internal const val LAT = 37.5665
internal val CREATED_AT: Instant = Instant.parse("2026-11-16T03:12:45Z")

internal fun review(id: Long = 17, rating: Int = 5, content: String? = null) = Review(
    id, restaurantId = 913, userId = 42, rating = rating, content = content, createdAt = CREATED_AT, lng = LNG, lat = LAT,
    visitedOn = LocalDate.of(2026, 12, 20), visibility = Visibility.PRIVATE, tags = emptyList(),
)

/** 저장 port 가짜. 반영 별점 전후(before, after)를 정해서 돌려준다. */
internal class FakeWritePort(
    private val calls: MutableList<String>,
    var before: Int? = null,
    var after: Int? = 5,
    private val failure: RuntimeException? = null,
) : ReviewWritePort {
    var lastNew: NewReview? = null
    var lastPatch: ReviewPatch? = null

    override fun create(userId: Long, restaurantId: Long, review: NewReview): ReviewWrite {
        calls += "create"; lastNew = review
        failure?.let { throw it }
        return ReviewWrite(review(rating = review.rating, content = review.content), before, after)
    }

    override fun update(userId: Long, reviewId: Long, patch: ReviewPatch): ReviewWrite {
        calls += "update"; lastPatch = patch
        failure?.let { throw it }
        return ReviewWrite(review(id = reviewId), before, after)
    }

    override fun delete(userId: Long, reviewId: Long): ReviewWrite {
        calls += "delete"
        failure?.let { throw it }
        return ReviewWrite(review(id = reviewId), before, after)
    }
}

internal class FakePublisher(private val calls: MutableList<String>, private val failure: RuntimeException? = null) : ReviewEventPublisher {
    val events = mutableListOf<VisitRatingChanged>()
    override fun publish(event: VisitRatingChanged) {
        calls += "publish"
        failure?.let { throw it }
        events += event
    }
}

internal class FakeTileCache(private val calls: MutableList<String>, private val failure: RuntimeException? = null) : TileCachePort {
    val evictions = mutableListOf<List<Tile>>()
    override fun get(tile: Tile): List<PlaceSummary>? = null
    override fun put(tile: Tile, places: List<PlaceSummary>, ttl: Duration) = Unit
    override fun evict(tiles: List<Tile>) {
        calls += "evict"; evictions += tiles
        failure?.let { throw it }
    }
}
