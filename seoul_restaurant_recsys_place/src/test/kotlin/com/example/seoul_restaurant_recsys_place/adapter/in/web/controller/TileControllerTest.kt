package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetTileUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.TileResult
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.TileCacheResult
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.http.MediaType
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import java.time.Instant
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

@WebMvcTest(controllers = [TileController::class, PlaceController::class, PlaceRecommendController::class, ReviewController::class])
@Import(TileControllerTest.FakeConfig::class)
class TileControllerTest {

    class FakeGetTile : GetTileUseCase {
        var lastTile: Tile? = null
        var cache = TileCacheResult.MISS

        override fun get(tile: Tile): TileResult {
            lastTile = tile
            return TileResult(tile, listOf(PlaceSummary(101, "예시식당", "KOREAN", 37.5665, 126.978, 120, 4.35)), cache)
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeGetTile() = FakeGetTile()

        @Bean
        fun fakeSearch() = object : SearchPlacesUseCase {
            override fun search(query: SearchPlacesQuery) = listOf(PlaceSummary(1, "a", "KOREAN", 37.5, 127.0, 0, null))
        }

        @Bean
        fun fakeRecommend() = object : RecommendPlacesUseCase {
            override fun recommend(query: RecommendPlacesQuery) = RecommendPlacesResult(RankingStrategy.POPULARITY, emptyList())
        }

        @Bean
        fun fakeEditReview() = object : com.example.seoul_restaurant_recsys_place.application.port.`in`.EditReviewUseCase {
            override fun update(userId: Long, reviewId: Long, patch: com.example.seoul_restaurant_recsys_place.domain.ReviewPatch) = error("unused")
            override fun delete(userId: Long, reviewId: Long) = error("unused")
        }

        @Bean
        fun fakePublicReviews() = object : com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicReviewsUseCase {
            override fun list(restaurantId: Long, viewerId: Long?, cursor: com.example.seoul_restaurant_recsys_place.domain.ReviewCursor?) =
                com.example.seoul_restaurant_recsys_place.domain.PublicReviewPage(emptyList(), null)
        }

        @Bean
        fun clock(): java.time.Clock = java.time.Clock.systemUTC()

        @Bean
        fun fakeCreateReview() = object : CreateReviewUseCase {
            override fun create(command: CreateReviewCommand) =
                Review(17, command.restaurantId, command.userId, command.review.rating, null, Instant.parse("2026-11-16T03:12:45Z"), 127.0, 37.5, command.review.visitedOn, command.review.visibility, emptyList())
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var useCase: FakeGetTile

    @BeforeTest
    fun reset() {
        useCase.lastTile = null
        useCase.cache = TileCacheResult.MISS
    }

    @Test
    fun `정상 요청이면 200, z x y items와 X-Cache 헤더`() {
        mockMvc.get("/api/v1/places/tiles/16/55883/25378").andExpect {
            status { isOk() }
            header { string("X-Cache", "MISS") }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.z") { value(16) }
            jsonPath("$.result.x") { value(55883) }
            jsonPath("$.result.y") { value(25378) }
            jsonPath("$.result.items[0].id") { value(101) }
            jsonPath("$.result.items[0].name") { value("예시식당") }
            jsonPath("$.result.items[0].category") { value("KOREAN") }
            jsonPath("$.result.items[0].lat") { value(37.5665) }
            jsonPath("$.result.items[0].lng") { value(126.978) }
            jsonPath("$.result.items[0].reviewCount") { value(120) }
            jsonPath("$.result.items[0].ratingAvg") { value(4.35) }
        }
        assertEquals(Tile(16, 55883, 25378), useCase.lastTile)
    }

    @Test
    fun `X-Cache는 HIT, BYPASS도 그대로 싣는다`() {
        listOf(TileCacheResult.HIT, TileCacheResult.BYPASS).forEach { result ->
            useCase.cache = result
            mockMvc.get("/api/v1/places/tiles/16/55883/25378").andExpect { header { string("X-Cache", result.name) } }
        }
    }

    @Test
    fun `잘못된 타일 좌표는 400 PLACE_INVALID_TILE`() {
        listOf("abc/0/0", "12/0/0", "19/0/0", "16/-1/0", "16/0/65536", "16/65536/0", "16/1.5/0", "16/0/x").forEach { path ->
            mockMvc.get("/api/v1/places/tiles/$path").andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_TILE") }
            }
        }
        assertNull(useCase.lastTile)
    }

    @Test
    fun `기존 bbox 조회, 추천, 리뷰 등록 경로는 그대로 동작한다`() {
        mockMvc.get("/api/v1/places?bbox=126.9,37.5,127.1,37.6").andExpect {
            status { isOk() }
            jsonPath("$.result.items[0].id") { value(1) }
        }
        mockMvc.get("/api/v1/places/recommend?bbox=126.9,37.5,127.1,37.6").andExpect {
            status { isOk() }
            jsonPath("$.result.strategy") { value("popularity") }
        }
        mockMvc.post("/api/v1/places/913/reviews") {
            header("X-User-Id", "42")
            contentType = MediaType.APPLICATION_JSON
            content = """{"rating":5}"""
        }.andExpect {
            status { isCreated() }
            jsonPath("$.result.restaurantId") { value(913) }
        }
        assertNull(useCase.lastTile)
    }
}
