package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateReviewException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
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

@WebMvcTest(controllers = [ReviewController::class, PlaceController::class, PlaceRecommendController::class])
@Import(ReviewControllerTest.FakeConfig::class)
class ReviewControllerTest {

    class FakeCreateReview : CreateReviewUseCase {
        var lastCommand: CreateReviewCommand? = null
        var failure: RuntimeException? = null

        override fun create(command: CreateReviewCommand): Review {
            lastCommand = command
            failure?.let { throw it }
            return Review(
                id = 17,
                restaurantId = command.restaurantId,
                userId = command.userId,
                rating = command.review.rating,
                content = command.review.content,
                createdAt = Instant.parse("2026-11-16T03:12:45Z"),
                lng = 126.978,
                lat = 37.5665,
            )
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeCreateReview() = FakeCreateReview()

        @Bean
        fun fakeSearch() = object : SearchPlacesUseCase {
            override fun search(query: SearchPlacesQuery) = listOf(PlaceSummary(1, "a", "KOREAN", 37.5, 127.0, 0, null))
        }

        @Bean
        fun fakeRecommend() = object : RecommendPlacesUseCase {
            override fun recommend(query: RecommendPlacesQuery) = RecommendPlacesResult(RankingStrategy.POPULARITY, emptyList())
        }
    }

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var useCase: FakeCreateReview

    @BeforeTest
    fun reset() {
        useCase.lastCommand = null
        useCase.failure = null
    }

    private fun postReview(id: String = "913", userId: String? = "42", body: String? = """{"rating":5,"content":"맛있어요"}""") =
        mockMvc.post("/api/v1/places/$id/reviews") {
            userId?.let { header("X-User-Id", it) }
            if (body != null) {
                contentType = MediaType.APPLICATION_JSON
                content = body
            }
        }

    @Test
    fun `정상 요청이면 201과 리뷰 본문`() {
        postReview().andExpect {
            status { isCreated() }
            jsonPath("$.code") { value(201) }
            jsonPath("$.result.id") { value(17) }
            jsonPath("$.result.restaurantId") { value(913) }
            jsonPath("$.result.userId") { value(42) }
            jsonPath("$.result.rating") { value(5) }
            jsonPath("$.result.content") { value("맛있어요") }
            jsonPath("$.result.createdAt") { value("2026-11-16T03:12:45Z") }
        }
        val command = useCase.lastCommand!!
        assertEquals(42, command.userId)
        assertEquals(913, command.restaurantId)
        assertEquals(5, command.review.rating)
        assertEquals("맛있어요", command.review.content)
    }

    @Test
    fun `content 없이도 201이고 content는 null`() {
        postReview(body = """{"rating":3}""").andExpect {
            status { isCreated() }
            jsonPath("$.result.content") { value(null as Any?) }
        }
        assertNull(useCase.lastCommand!!.review.content)
    }

    @Test
    fun `tags를 고르면 중복을 하나로 쳐서 넘기고, tags가 없거나 null이거나 빈 배열이면 빈 집합`() {
        postReview(body = """{"rating":5,"tags":["SOLO","VALUE","SOLO"]}""").andExpect { status { isCreated() } }
        assertEquals(setOf(ReviewTag.SOLO, ReviewTag.VALUE), useCase.lastCommand!!.review.tags)

        listOf("""{"rating":5}""", """{"rating":5,"tags":null}""", """{"rating":5,"tags":[]}""").forEach { body ->
            useCase.lastCommand = null
            postReview(body = body).andExpect { status { isCreated() } }
            assertEquals(emptySet(), useCase.lastCommand!!.review.tags, body)
        }
    }

    @Test
    fun `모르는 tags 코드나 배열이 아닌 tags는 400 PLACE_INVALID_REVIEW이고 저장을 부르지 않는다`() {
        listOf(
            """{"rating":5,"tags":["NOISY"]}""",
            """{"rating":5,"tags":["SOLO","solo"]}""",
            """{"rating":5,"tags":"SOLO"}""",
            """{"rating":5,"tags":[1]}""",
            """{"rating":5,"tags":[null]}""",
        ).forEach { body ->
            postReview(body = body).andExpect {
                status { isBadRequest() }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") }
            }
        }
        assertNull(useCase.lastCommand)
    }

    @Test
    fun `X-User-Id가 없으면 401 PLACE_AUTH_REQUIRED`() {
        postReview(userId = null).andExpect {
            status { isUnauthorized() }
            jsonPath("$.code") { value(401) }
            jsonPath("$.result.errorCode") { value("PLACE_AUTH_REQUIRED") }
        }
        assertNull(useCase.lastCommand)
    }

    @Test
    fun `X-User-Id가 양의 정수가 아니면 400 PLACE_INVALID_USER_ID`() {
        listOf("abc", "0", "-1", "").forEach { userId ->
            postReview(userId = userId).andExpect {
                status { isBadRequest() }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_USER_ID") }
            }
        }
    }

    @Test
    fun `경로 id가 양의 정수가 아니면 400 PLACE_INVALID_RESTAURANT_ID`() {
        listOf("abc", "0", "-1", "1.5").forEach { id ->
            postReview(id = id).andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_RESTAURANT_ID") }
            }
        }
    }

    @Test
    fun `X-User-Id 오류가 경로 id 오류보다 먼저다`() {
        postReview(id = "abc", userId = null).andExpect {
            jsonPath("$.result.errorCode") { value("PLACE_AUTH_REQUIRED") }
        }
    }

    @Test
    fun `잘못된 본문은 400 PLACE_INVALID_REVIEW`() {
        listOf(
            null,
            "",
            "not json",
            "[]",
            "{}",
            """{"content":"x"}""",
            """{"rating":"5"}""",
            """{"rating":5.0}""",
            """{"rating":0}""",
            """{"rating":6}""",
            """{"rating":null}""",
            """{"rating":5,"content":123}""",
            """{"rating":5,"content":"${"가".repeat(1001)}"}""",
        ).forEach { body ->
            postReview(body = body).andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") }
            }
        }
        assertNull(useCase.lastCommand)
    }

    @Test
    fun `content는 코드 포인트 기준 - 이모지 1000개는 201, 1001개는 400`() {
        postReview(body = """{"rating":5,"content":"${"😀".repeat(1000)}"}""").andExpect { status { isCreated() } }
        postReview(body = """{"rating":5,"content":"${"😀".repeat(1001)}"}""").andExpect {
            status { isBadRequest() }
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") }
        }
    }

    @Test
    fun `음식점 없음은 404, 중복 리뷰는 409`() {
        useCase.failure = RestaurantNotFoundException(913)
        postReview().andExpect {
            status { isNotFound() }
            jsonPath("$.code") { value(404) }
            jsonPath("$.result.errorCode") { value("PLACE_RESTAURANT_NOT_FOUND") }
        }
        useCase.failure = DuplicateReviewException(42, 913)
        postReview().andExpect {
            status { isConflict() }
            jsonPath("$.code") { value(409) }
            jsonPath("$.result.errorCode") { value("PLACE_REVIEW_DUPLICATE") }
        }
    }

    @Test
    fun `리뷰 조회 GET은 405 PLACE_METHOD_NOT_ALLOWED`() {
        mockMvc.get("/api/v1/places/1/reviews").andExpect {
            status { isMethodNotAllowed() }
            jsonPath("$.result.errorCode") { value("PLACE_METHOD_NOT_ALLOWED") }
        }
    }

    @Test
    fun `기존 bbox 조회와 추천 경로는 그대로 동작한다`() {
        mockMvc.get("/api/v1/places?bbox=126.9,37.5,127.1,37.6").andExpect {
            status { isOk() }
            jsonPath("$.result.items[0].id") { value(1) }
        }
        mockMvc.get("/api/v1/places/recommend?bbox=126.9,37.5,127.1,37.6").andExpect {
            status { isOk() }
            jsonPath("$.result.strategy") { value("popularity") }
        }
    }
}
