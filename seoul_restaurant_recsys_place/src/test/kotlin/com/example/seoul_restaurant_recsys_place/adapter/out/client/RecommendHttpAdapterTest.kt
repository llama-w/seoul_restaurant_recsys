package com.example.seoul_restaurant_recsys_place.adapter.out.client

import com.example.seoul_restaurant_recsys_place.config.RecommendClientProperties
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.Ranking
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import com.example.seoul_restaurant_recsys_place.support.kv
import org.slf4j.MDC
import org.yaml.snakeyaml.Yaml
import tools.jackson.databind.json.JsonMapper
import java.io.File
import java.net.ServerSocket
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RecommendHttpAdapterTest {

    private val ids = listOf(101L, 205L, 330L)

    private fun props(baseUrl: String) = RecommendClientProperties(
        baseUrl = baseUrl,
        connectTimeout = Duration.ofMillis(100),
        readTimeout = Duration.ofMillis(300),
    )

    private val popularity = Ranking(RankingStrategy.POPULARITY, ids)

    /** 계약 파일의 200 응답 예시를 JSON 문자열로 꺼낸다. */
    @Suppress("UNCHECKED_CAST")
    private fun contractExample(name: String): String {
        val doc = Yaml().load<Map<String, Any>>(File("../contracts/openapi/recommend-internal.yml").readText())
        fun Any?.m() = this as Map<String, Any?>
        val value = doc.m()["paths"].m()["/internal/v1/rank"].m()["post"].m()["responses"].m()["200"].m()["content"]
            .m()["application/json"].m()["examples"].m()[name].m()["value"]
        return JsonMapper().writeValueAsString(value)
    }

    @Test
    fun `계약의 als 예시 응답을 Ranking(ALS)로 변환한다`() {
        val example = contractExample("als")
        StubRecommendServer { _, ex -> respond(ex, 200, example) }.use { stub ->
            val ranking = RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            assertEquals(Ranking(RankingStrategy.ALS, listOf(205, 101, 330)), ranking)
        }
    }

    @Test
    fun `계약의 popularity 예시 응답(modelRunId null)도 변환한다`() {
        val example = contractExample("popularity")
        StubRecommendServer { _, ex -> respond(ex, 200, example) }.use { stub ->
            val ranking = RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            assertEquals(Ranking(RankingStrategy.POPULARITY, listOf(101, 205, 330)), ranking)
        }
    }

    @Test
    fun `POST rank에 X-User-Id, X-Request-Id, 후보 ID를 순서 그대로 보낸다`() {
        val example = contractExample("als")
        StubRecommendServer { _, ex -> respond(ex, 200, example) }.use { stub ->
            MDC.put(REQUEST_ID_MDC_KEY, "r-1")
            try {
                RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            } finally {
                MDC.remove(REQUEST_ID_MDC_KEY)
            }
            val request = stub.requests.single()
            assertEquals("POST", request.method)
            assertEquals("/internal/v1/rank", request.path)
            assertEquals("7", request.headers["x-user-id"])
            assertEquals("r-1", request.headers["x-request-id"])
            assertTrue(request.headers["content-type"]!!.startsWith("application/json"))
            assertEquals(listOf(101, 205, 330), JsonMapper().readTree(request.body)["candidateIds"].let { n -> (0 until n.size()).map { n.get(it).asInt() } })
        }
    }

    @Test
    fun `MDC에 요청 ID가 없으면 X-Request-Id를 보내지 않는다`() {
        StubRecommendServer { _, ex -> respond(ex, 200, contractExample("als")) }.use { stub ->
            RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            assertNull(stub.requests.single().headers["x-request-id"])
        }
    }

    @Test
    fun `503 500 400 응답은 예외 없이 입력 순서의 popularity`() {
        listOf(503, 500, 400).forEach { status ->
            StubRecommendServer { _, ex -> respond(ex, status, "{\"code\":$status,\"result\":{\"errorCode\":\"X\",\"message\":\"m\"}}") }.use { stub ->
                assertEquals(popularity, RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids), "status $status")
            }
        }
    }

    @Test
    fun `read-timeout보다 늦게 응답하면 약 300ms 안에 폴백하고 재시도하지 않는다`() {
        StubRecommendServer { _, ex ->
            Thread.sleep(1000)
            runCatching { respond(ex, 200, contractExample("als")) }
        }.use { stub ->
            val started = System.nanoTime()
            val ranking = RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            val elapsedMs = (System.nanoTime() - started) / 1_000_000

            assertEquals(popularity, ranking)
            assertTrue(elapsedMs < 800, "폴백이 너무 늦다: ${elapsedMs}ms")
            assertEquals(1, stub.requests.size)
        }
    }

    @Test
    fun `헤더는 빨리 오고 본문이 늦어도 read-timeout 근처에서 폴백한다`() {
        StubRecommendServer { _, ex ->
            val bytes = contractExample("als").toByteArray()
            ex.responseHeaders.add("Content-Type", "application/json")
            ex.sendResponseHeaders(200, bytes.size.toLong())
            ex.responseBody.flush()
            Thread.sleep(1000)
            runCatching { ex.responseBody.write(bytes) }
        }.use { stub ->
            val started = System.nanoTime()
            val ranking = RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids)
            val elapsedMs = (System.nanoTime() - started) / 1_000_000

            assertEquals(popularity, ranking)
            assertTrue(elapsedMs < 800, "본문 지연 폴백이 너무 늦다: ${elapsedMs}ms")
        }
    }

    @Test
    fun `연결 거부(닫힌 포트)면 입력 순서의 popularity`() {
        val closedPort = ServerSocket(0).use { it.localPort }
        assertEquals(popularity, RecommendHttpAdapter(props("http://127.0.0.1:$closedPort")).rank(7, ids))
    }

    @Test
    fun `JSON이 아닌 본문이나 알 수 없는 strategy는 폴백`() {
        listOf("not json", "{\"code\":200,\"result\":{\"strategy\":\"foo\",\"modelRunId\":1,\"rankedIds\":[1]}}", "{\"code\":200}").forEach { body ->
            StubRecommendServer { _, ex -> respond(ex, 200, body) }.use { stub ->
                assertEquals(popularity, RecommendHttpAdapter(props(stub.baseUrl)).rank(7, ids), body)
            }
        }
    }

    @Test
    fun `폴백하면 recommend rank failed 를 WARN 으로 사유·requestId 와 남긴다`() {
        val closedPort = ServerSocket(0).use { it.localPort }
        LogCapture(RecommendHttpAdapter::class.java).use { logs ->
            MDC.put(REQUEST_ID_MDC_KEY, "r-fallback")
            try {
                RecommendHttpAdapter(props("http://127.0.0.1:$closedPort")).rank(7, ids)
            } finally {
                MDC.remove(REQUEST_ID_MDC_KEY)
            }

            val event = logs.withMessage("recommend rank failed").single()
            assertEquals("WARN", event.level.toString())
            assertEquals("connect", event.kv("reason"))
            assertEquals("r-fallback", event.mdcPropertyMap[REQUEST_ID_MDC_KEY])
        }
    }
}
