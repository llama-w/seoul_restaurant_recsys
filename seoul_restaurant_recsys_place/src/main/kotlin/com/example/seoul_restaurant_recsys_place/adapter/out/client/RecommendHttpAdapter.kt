package com.example.seoul_restaurant_recsys_place.adapter.out.client

import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.config.RecommendClientProperties
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.Ranking
import com.example.seoul_restaurant_recsys_place.domain.RankingStrategy
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.http.MediaType
import org.springframework.http.client.JdkClientHttpRequestFactory
import org.springframework.stereotype.Component
import org.springframework.web.client.RestClient
import org.springframework.web.client.RestClientResponseException
import java.net.http.HttpClient
import java.net.http.HttpConnectTimeoutException
import java.net.http.HttpTimeoutException

/**
 * recommend `POST /internal/v1/rank` 호출. 재시도 없음.
 * 어떤 실패든(연결, 타임아웃, 비 2xx, 잘못된 본문, 모르는 strategy) 예외 없이 입력 순서의 POPULARITY 로 폴백한다.
 */
@Component
class RecommendHttpAdapter(properties: RecommendClientProperties) : RankingPort {

    private val log = LoggerFactory.getLogger(javaClass)

    private val client: RestClient = RestClient.builder()
        .baseUrl(properties.baseUrl)
        .requestFactory(
            JdkClientHttpRequestFactory(
                HttpClient.newBuilder()
                    .version(HttpClient.Version.HTTP_1_1)
                    .connectTimeout(properties.connectTimeout)
                    .build(),
            ).apply { setReadTimeout(properties.readTimeout) },
        )
        .build()

    override fun rank(userId: Long, candidateIds: List<Long>): Ranking {
        val fallback = Ranking(RankingStrategy.POPULARITY, candidateIds)
        val requestId = MDC.get(REQUEST_ID_MDC_KEY)
        return try {
            val response = client.post()
                .uri("/internal/v1/rank")
                .contentType(MediaType.APPLICATION_JSON)
                .header("X-User-Id", userId.toString())
                .headers { headers -> requestId?.let { headers.set("X-Request-Id", it) } }
                .body(RankRequest(candidateIds))
                .retrieve()
                .body(RankEnvelope::class.java)
            toRanking(response) ?: run {
                warn("invalid-body", requestId, null)
                fallback
            }
        } catch (e: RestClientResponseException) {
            warn("status=${e.statusCode.value()}", requestId, e)
            fallback
        } catch (e: Exception) {
            warn(reason(e), requestId, e)
            fallback
        }
    }

    private fun toRanking(response: RankEnvelope?): Ranking? {
        val result = response?.result ?: return null
        val strategy = when (result.strategy) {
            "als" -> RankingStrategy.ALS
            "popularity" -> RankingStrategy.POPULARITY
            else -> return null
        }
        return Ranking(strategy, result.rankedIds ?: return null)
    }

    private fun reason(e: Exception): String {
        generateSequence<Throwable>(e) { it.cause }.forEach {
            when (it) {
                is HttpConnectTimeoutException -> return "connect-timeout"
                is HttpTimeoutException -> return "timeout"
                is java.net.ConnectException -> return "connect"
            }
        }
        return if (e is org.springframework.web.client.ResourceAccessException) "io" else "invalid-body"
    }

    private fun warn(reason: String, requestId: String?, e: Exception?) {
        // requestId 는 요청 스레드의 MDC 로 실린다 (popularity 로 폴백)
        log.atWarn()
            .setMessage("recommend rank failed")
            .addKeyValue("reason", reason)
            .addKeyValue("cause", e?.message)
            .log()
    }

    private data class RankRequest(val candidateIds: List<Long>)

    private data class RankEnvelope(val code: Int? = null, val result: RankResultBody? = null)

    private data class RankResultBody(
        val strategy: String? = null,
        val modelRunId: Long? = null,
        val rankedIds: List<Long>? = null,
    )
}
