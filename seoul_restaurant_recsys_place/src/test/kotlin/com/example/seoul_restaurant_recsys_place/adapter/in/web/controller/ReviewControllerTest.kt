package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewCommand
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesResult
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesQuery
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.EditReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.RestaurantNotFoundException
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.domain.Review
import com.example.seoul_restaurant_recsys_place.domain.ReviewPatch
import com.example.seoul_restaurant_recsys_place.domain.ReviewTag
import com.example.seoul_restaurant_recsys_place.domain.Visibility
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Import
import org.springframework.http.MediaType
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.delete
import org.springframework.test.web.servlet.patch
import org.springframework.test.web.servlet.post
import java.time.Clock
import java.time.Instant
import java.time.LocalDate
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
                visitedOn = command.review.visitedOn,
                visibility = command.review.visibility,
                tags = command.review.tags.sorted(),
            )
        }
    }

    class FakeEditReview : EditReviewUseCase {
        var lastPatch: ReviewPatch? = null
        var deleted: Long? = null
        var failure: RuntimeException? = null

        override fun update(userId: Long, reviewId: Long, patch: ReviewPatch): Review {
            lastPatch = patch
            failure?.let { throw it }
            return Review(reviewId, 913, userId, patch.rating ?: 4, null, Instant.parse("2026-11-16T03:12:45Z"), 126.978, 37.5665,
                patch.visitedOn ?: LocalDate.of(2026, 12, 1), patch.visibility ?: Visibility.PRIVATE, emptyList())
        }

        override fun delete(userId: Long, reviewId: Long) {
            failure?.let { throw it }
            deleted = reviewId
        }
    }

    @TestConfiguration
    class FakeConfig {
        @Bean
        fun fakeCreateReview() = FakeCreateReview()

        @Bean
        fun fakeEditReview() = FakeEditReview()

        @Bean
        fun fakePublicReviews() = object : com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicReviewsUseCase {
            override fun list(restaurantId: Long, viewerId: Long?, cursor: com.example.seoul_restaurant_recsys_place.domain.ReviewCursor?) =
                com.example.seoul_restaurant_recsys_place.domain.PublicReviewPage(emptyList(), null)
        }

        @Bean
        fun clock(): Clock = Clock.fixed(Instant.parse("2026-12-25T03:00:00Z"), VisitDates.ZONE)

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

    @Autowired
    lateinit var edit: FakeEditReview

    @BeforeTest
    fun reset() {
        useCase.lastCommand = null
        useCase.failure = null
        edit.lastPatch = null
        edit.deleted = null
        edit.failure = null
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
    fun `음식점 없음은 404 PLACE_RESTAURANT_NOT_FOUND`() {
        useCase.failure = RestaurantNotFoundException(913)
        postReview().andExpect {
            status { isNotFound() }
            jsonPath("$.code") { value(404) }
            jsonPath("$.result.errorCode") { value("PLACE_RESTAURANT_NOT_FOUND") }
        }
    }

    @Test
    fun `간 날짜와 공개 여부를 생략하면 오늘(서울)과 PRIVATE으로 201`() {
        postReview(body = """{"rating":4}""").andExpect {
            status { isCreated() }
            jsonPath("$.result.visitedOn") { value("2026-12-25") }
            jsonPath("$.result.visibility") { value("PRIVATE") }
            jsonPath("$.result.tags") { isArray() }
        }
    }

    @Test
    fun `내일 날짜나 모르는 공개 값은 400 PLACE_INVALID_REVIEW`() {
        listOf("""{"rating":4,"visitedOn":"2026-12-26"}""", """{"rating":4,"visibility":"FRIENDS"}""").forEach { body ->
            postReview(body = body).andExpect {
                status { isBadRequest() }
                jsonPath("$.code") { value(400) }
                jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") }
            }
        }
    }

    private fun patchReview(id: String = "17", userId: String? = "42", body: String = """{"rating":2}""") =
        mockMvc.patch("/api/v1/places/reviews/$id") {
            userId?.let { header("X-User-Id", it) }
            contentType = MediaType.APPLICATION_JSON
            content = body
        }

    private fun deleteReview(id: String = "17", userId: String? = "42") =
        mockMvc.delete("/api/v1/places/reviews/$id") { userId?.let { header("X-User-Id", it) } }

    @Test
    fun `고치기는 200과 고친 일기`() {
        patchReview(body = """{"rating":2,"visitedOn":"2026-11-01"}""").andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.id") { value(17) }
            jsonPath("$.result.rating") { value(2) }
            jsonPath("$.result.visitedOn") { value("2026-11-01") }
        }
        assertEquals(LocalDate.of(2026, 11, 1), edit.lastPatch!!.visitedOn)
    }

    @Test
    fun `지우기는 200과 id, deleted true`() {
        deleteReview().andExpect {
            status { isOk() }
            jsonPath("$.code") { value(200) }
            jsonPath("$.result.id") { value(17) }
            jsonPath("$.result.deleted") { value(true) }
        }
        assertEquals(17, edit.deleted)
    }

    @Test
    fun `고치기와 지우기는 헤더가 없으면 401 PLACE_AUTH_REQUIRED`() {
        listOf(patchReview(userId = null), deleteReview(userId = null)).forEach {
            it.andExpect {
                status { isUnauthorized() }
                jsonPath("$.code") { value(401) }
                jsonPath("$.result.errorCode") { value("PLACE_AUTH_REQUIRED") }
            }
        }
    }

    @Test
    fun `없거나 남의 일기, 잘못된 일기 번호는 404 PLACE_REVIEW_NOT_FOUND`() {
        edit.failure = ReviewNotFoundException(17)
        listOf(patchReview(), deleteReview()).forEach {
            it.andExpect {
                status { isNotFound() }
                jsonPath("$.code") { value(404) }
                jsonPath("$.result.errorCode") { value("PLACE_REVIEW_NOT_FOUND") }
            }
        }
        edit.failure = null
        listOf(patchReview(id = "abc"), deleteReview(id = "0")).forEach {
            it.andExpect {
                status { isNotFound() }
                jsonPath("$.result.errorCode") { value("PLACE_REVIEW_NOT_FOUND") }
            }
        }
    }

    @Test
    fun `고치기 본문 오류는 400 PLACE_INVALID_REVIEW`() {
        patchReview(body = """{"rating":"5"}""").andExpect {
            status { isBadRequest() }
            jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") }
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
