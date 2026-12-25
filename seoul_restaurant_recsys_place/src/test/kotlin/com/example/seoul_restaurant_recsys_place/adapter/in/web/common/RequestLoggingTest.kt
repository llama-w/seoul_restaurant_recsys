package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.LocationSearchController
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.PlaceController
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.PlaceRecommendController
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.ReviewController
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.TileController
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetTileUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchLocationsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.TileResult
import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import com.example.seoul_restaurant_recsys_place.domain.LocationResult
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.TileCacheResult
import java.time.Instant
import java.time.OffsetDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.junit.jupiter.api.extension.ExtendWith
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.test.system.CapturedOutput
import org.springframework.boot.test.system.OutputCaptureExtension
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper

@WebMvcTest(
    controllers = [PlaceController::class, PlaceRecommendController::class, TileController::class, ReviewController::class, LocationSearchController::class],
)
@Import(RequestLoggingTest.FakeConfig::class)
@ExtendWith(OutputCaptureExtension::class)
class RequestLoggingTest {

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeSearch() = object : SearchPlacesUseCase {
            override fun search(query: SearchPlacesQuery) = listOf(PlaceSummary(1, "a", "KOREAN", 37.5, 127.0, 0, null))
        }

        @Bean
        fun fakeLocationSearch() = object : SearchLocationsUseCase {
            override fun search(query: LocationQuery) = emptyList<LocationResult>()
        }

        @Bean
        fun fakeRecommend() = object : RecommendPlacesUseCase {
            override fun recommend(query: RecommendPlacesQuery) = RecommendPlacesResult(RankingStrategy.ALS, emptyList())
        }

        @Bean
        fun fakeTile() = object : GetTileUseCase {
            override fun get(tile: Tile) = TileResult(tile, emptyList(), TileCacheResult.HIT)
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
        fun fakeReview() = object : CreateReviewUseCase {
            override fun create(command: CreateReviewCommand) =
                Review(1, command.restaurantId, command.userId, 5, null, Instant.EPOCH, 127.0, 37.5, command.review.visitedOn, command.review.visibility, emptyList())
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    private val json = JsonMapper()
    private val bbox = "126.9,37.5,127.1,37.6"

    private fun completed(output: CapturedOutput, requestId: String): JsonNode =
        output.out.lines()
            .filter { it.startsWith("{") }
            .map { json.readTree(it) }
            .single { it.path("message").asString() == "request completed" && it.path("requestId").asString() == requestId }

    @Test
    fun `bbox 조회 요청 완료 로그는 공통 필드와 요청 필드를 가진 한 줄 JSON`(output: CapturedOutput) {
        mockMvc.get("/api/v1/places?bbox=$bbox&limit=10") { header("X-Request-Id", "r-4") }

        val line = completed(output, "r-4")
        assertTrue(OffsetDateTime.parse(line.get("timestamp").asString()).offset.totalSeconds == 0)
        assertTrue(line.get("timestamp").asString().endsWith("Z"))
        assertEquals("INFO", line.get("level").asString())
        assertEquals("place", line.get("service").asString())
        assertEquals("GET", line.get("method").asString())
        assertEquals("/api/v1/places", line.get("path").asString())
        assertEquals(200, line.get("status").intValue())
        assertTrue(line.get("durationMs").isNumber)
        val keys = line.propertyNames().toSet()
        listOf("@timestamp", "@version", "level_value", "thread_name").forEach { assertFalse(it in keys, "$it in $keys") }
        assertFalse("userId" in keys)
    }

    @Test
    fun `타일 조회는 cache가 응답 X-Cache와 같다`(output: CapturedOutput) {
        val response = mockMvc.get("/api/v1/places/tiles/16/55883/25378") { header("X-Request-Id", "r-tile") }.andReturn().response

        assertEquals(response.getHeader("X-Cache"), completed(output, "r-tile").get("cache").asString())
    }

    @Test
    fun `추천 조회는 strategy가 응답 strategy와 같다`(output: CapturedOutput) {
        mockMvc.get("/api/v1/places/recommend?bbox=$bbox") {
            header("X-Request-Id", "r-rec")
            header("X-User-Id", "1000000")
        }

        val line = completed(output, "r-rec")
        assertEquals("als", line.get("strategy").asString())
        assertEquals("1000000", line.get("userId").asString())
    }

    @Test
    fun `Authorization 헤더 값과 쿼리스트링은 어느 줄에도 없다`(output: CapturedOutput) {
        mockMvc.get("/api/v1/places?bbox=$bbox&secret=query-secret-value") {
            header("X-Request-Id", "r-auth")
            header("Authorization", "Bearer super-secret-token-value")
            header("X-User-Id", "42")
        }

        assertEquals("42", completed(output, "r-auth").get("userId").asString())
        assertFalse(output.out.contains("super-secret-token-value"))
        assertFalse(output.out.contains("query-secret-value"))
    }

    @Test
    fun `4xx도 남고 레벨은 INFO, 경로에 쿼리가 없다`(output: CapturedOutput) {
        mockMvc.get("/api/v1/places?bbox=abc") { header("X-Request-Id", "r-400") }

        val line = completed(output, "r-400")
        assertEquals(400, line.get("status").intValue())
        assertEquals("INFO", line.get("level").asString())
        assertEquals("/api/v1/places", line.get("path").asString())
    }

    @Test
    fun `주소 검색 로그에는 경로만 있고 검색어는 어느 줄에도 없다`(output: CapturedOutput) {
        mockMvc.get("/api/v1/places/search") {
            param("q", "비밀검색어 396")
            header("X-Request-Id", "r-search")
        }
        mockMvc.get("/api/v1/places/search") {
            param("q", "비")
            header("X-Request-Id", "r-search-400")
        }

        assertEquals("/api/v1/places/search", completed(output, "r-search").get("path").asString())
        assertEquals(400, completed(output, "r-search-400").get("status").intValue())
        assertFalse(output.out.contains("비밀검색어"))
        assertFalse(output.out.contains("q="))
    }
}
