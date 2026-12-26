package com.example.seoul_restaurant_recsys_place.adapter.out.client

import com.example.seoul_restaurant_recsys_place.config.AuthClientProperties
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import org.slf4j.MDC
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** auth 닉네임 호출 (contracts/openapi/auth-internal.yml). 어떤 실패든 빈 맵이다. */
class AuthHttpAdapterTest {

    private fun adapter(baseUrl: String) =
        AuthHttpAdapter(AuthClientProperties(baseUrl, Duration.ofMillis(100), Duration.ofMillis(300)))

    private fun findWith(status: Int, body: String, delayMillis: Long = 0): Map<Long, String> =
        StubRecommendServer { _, exchange ->
            Thread.sleep(delayMillis)
            respond(exchange, status, body)
        }.use { adapter(it.baseUrl).findNicknames(listOf(1, 2)) }

    @Test
    fun `id 묶음을 보내고 requestId 를 전달한다`() {
        StubRecommendServer { _, exchange ->
            respond(exchange, 200, """{"code":200,"result":{"items":[{"id":2,"nickname":"판다"}]}}""")
        }.use { server ->
            MDC.put(REQUEST_ID_MDC_KEY, "req-1")

            val found = try {
                adapter(server.baseUrl).findNicknames(listOf(1, 2))
            } finally {
                MDC.remove(REQUEST_ID_MDC_KEY)
            }

            assertEquals(mapOf(2L to "판다"), found)
            val request = server.requests.single()
            assertEquals("POST", request.method)
            assertEquals("/internal/v1/users/nicknames", request.path)
            assertEquals("""{"userIds":[1,2]}""", request.body)
            assertEquals("req-1", request.headers["x-request-id"])
        }
    }

    @Test
    fun `오류 응답, 잘못된 본문, 시간 초과, 연결 실패는 빈 맵`() {
        assertTrue(findWith(500, """{"code":500}""").isEmpty())
        assertTrue(findWith(200, "not json").isEmpty())
        assertTrue(findWith(200, """{"code":200}""").isEmpty())
        assertTrue(findWith(200, """{"code":200,"result":{"items":[{"id":1}]}}""").isEmpty())
        val late = """{"code":200,"result":{"items":[{"id":1,"nickname":"판다"}]}}"""
        assertTrue(findWith(200, late, delayMillis = 800).isEmpty())
        val closedUrl = StubRecommendServer { _, _ -> }.use { it.baseUrl }
        assertTrue(adapter(closedUrl).findNicknames(listOf(1)).isEmpty())
    }
}
