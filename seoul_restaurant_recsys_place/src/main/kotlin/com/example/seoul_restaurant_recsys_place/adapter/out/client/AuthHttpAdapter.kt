package com.example.seoul_restaurant_recsys_place.adapter.out.client

import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.config.AuthClientProperties
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.http.MediaType
import org.springframework.http.client.JdkClientHttpRequestFactory
import org.springframework.stereotype.Component
import org.springframework.web.client.RestClient
import java.net.http.HttpClient

/**
 * auth `POST /internal/v1/users/nicknames` 호출 (contracts/openapi/auth-internal.yml). 재시도 없음.
 * 어떤 실패든(연결, 타임아웃, 비 2xx, 잘못된 본문) 예외 없이 빈 맵이다.
 */
@Component
class AuthHttpAdapter(properties: AuthClientProperties) : NicknamePort {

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

    override fun findNicknames(userIds: List<Long>): Map<Long, String> {
        val requestId = MDC.get(REQUEST_ID_MDC_KEY)
        return try {
            val response = client.post()
                .uri("/internal/v1/users/nicknames")
                .contentType(MediaType.APPLICATION_JSON)
                .headers { headers -> requestId?.let { headers.set("X-Request-Id", it) } }
                .body(NicknamesRequest(userIds))
                .retrieve()
                .body(NicknamesEnvelope::class.java)
            val items = requireNotNull(response?.result?.items) { "invalid body" }
            items.associate { requireNotNull(it.id) to requireNotNull(it.nickname) }
        } catch (e: Exception) {
            log.atWarn()
                .setMessage("auth nicknames failed")
                .addKeyValue("cause", e.message)
                .log()
            emptyMap()
        }
    }

    private data class NicknamesRequest(val userIds: List<Long>)

    private data class NicknamesEnvelope(val result: NicknamesBody? = null)

    private data class NicknamesBody(val items: List<NicknameBody>? = null)

    private data class NicknameBody(val id: Long? = null, val nickname: String? = null)
}
