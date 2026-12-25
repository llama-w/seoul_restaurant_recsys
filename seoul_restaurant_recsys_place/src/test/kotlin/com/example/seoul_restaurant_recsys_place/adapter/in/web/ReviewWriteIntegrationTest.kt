package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.delete
import org.springframework.test.web.servlet.patch
import org.springframework.test.web.servlet.post
import tools.jackson.databind.json.JsonMapper
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals

/** 일기 쓰기·고치기·지우기를 HTTP로 한 번씩 (spec/features/place-visit-diary.md "place: 쓰기", "고치기, 지우기"). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class ReviewWriteIntegrationTest {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    private val mapper = JsonMapper()
    private var place = 0L

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review_tag, review, restaurant_stat, restaurant, deleted_user RESTART IDENTITY CASCADE").update()
        place = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active)
            VALUES ('test', 'a', 'a', 'KOREAN', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true) RETURNING id
            """.trimIndent()
        ).query(Long::class.java).single()
    }

    private fun rows(): Long = jdbc.sql("SELECT count(*) FROM review").query(Long::class.java).single()

    private fun write(body: String, user: String = "42") = mockMvc.post("/api/v1/places/$place/reviews") {
        header("X-User-Id", user); contentType = MediaType.APPLICATION_JSON; content = body
    }

    private fun idOf(body: String) = mapper.readTree(body).get("result").get("id").longValue()

    @Test
    fun `생략하면 오늘이고 같은 가게에 두 번째도 201이다`() {
        write("""{"rating":4}""").andExpect {
            status { isCreated() }
            jsonPath("$.result.visitedOn") { value(LocalDate.now(VisitDates.ZONE).toString()) }
        }
        write("""{"rating":5,"visitedOn":"2026-12-01"}""").andExpect { status { isCreated() } }
        assertEquals(2, rows())
    }

    @Test
    fun `visibility PUBLIC을 보내도 201이고 응답에 visibility가 없다`() {
        write("""{"rating":4,"visibility":"PUBLIC"}""").andExpect {
            status { isCreated() }
            jsonPath("$.result.visibility") { doesNotExist() }
        }
    }

    @Test
    fun `잘못된 날짜는 400이고 행이 생기지 않는다`() {
        listOf("""{"rating":4,"visitedOn":"1999-12-31"}""", """{"rating":4,"visitedOn":"2026-13-01"}""")
            .forEach { body -> write(body).andExpect { status { isBadRequest() }; jsonPath("$.result.errorCode") { value("PLACE_INVALID_REVIEW") } } }
        assertEquals(0, rows())
    }

    @Test
    fun `고치기는 준 필드만 바꾸고 남의 일기는 404, 지우기는 처음 200 다음 404`() {
        val id = idOf(write("""{"rating":4,"content":"좋아요","tags":["SOLO"]}""").andReturn().response.contentAsString)

        mockMvc.patch("/api/v1/places/reviews/$id") { header("X-User-Id", "42"); contentType = MediaType.APPLICATION_JSON; content = """{"rating":2}""" }
            .andExpect {
                status { isOk() }
                jsonPath("$.result.rating") { value(2) }
                jsonPath("$.result.content") { value("좋아요") }
                jsonPath("$.result.tags[0]") { value("SOLO") }
            }
        mockMvc.patch("/api/v1/places/reviews/$id") { header("X-User-Id", "7"); contentType = MediaType.APPLICATION_JSON; content = """{"rating":1}""" }
            .andExpect { status { isNotFound() }; jsonPath("$.result.errorCode") { value("PLACE_REVIEW_NOT_FOUND") } }
        mockMvc.delete("/api/v1/places/reviews/$id") { header("X-User-Id", "42") }
            .andExpect { status { isOk() }; jsonPath("$.result.deleted") { value(true) } }
        mockMvc.delete("/api/v1/places/reviews/$id") { header("X-User-Id", "42") }
            .andExpect { status { isNotFound() } }
        mockMvc.delete("/api/v1/places/reviews/$id").andExpect { status { isUnauthorized() } }
    }
}
