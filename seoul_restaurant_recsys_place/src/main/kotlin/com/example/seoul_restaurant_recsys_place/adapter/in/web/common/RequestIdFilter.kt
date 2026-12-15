package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller.TileController
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import jakarta.servlet.FilterChain
import jakarta.servlet.http.HttpServletRequest
import jakarta.servlet.http.HttpServletResponse
import java.util.UUID
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.slf4j.event.Level
import org.springframework.stereotype.Component
import org.springframework.web.filter.OncePerRequestFilter

/**
 * X-Request-Id를 읽거나 생성해 로그(MDC), 요청 속성, 응답 헤더에 싣고,
 * 응답 뒤 요청 완료 로그(`request completed`)를 남긴다 (spec/features/infra-json-logging.md).
 */
@Component
class RequestIdFilter : OncePerRequestFilter() {

    private val requestLog = LoggerFactory.getLogger("request")

    override fun doFilterInternal(request: HttpServletRequest, response: HttpServletResponse, chain: FilterChain) {
        val started = System.nanoTime()
        val requestId = request.getHeader(HEADER)?.takeIf { it.isNotBlank() } ?: UUID.randomUUID().toString()
        request.setAttribute(ATTRIBUTE, requestId)
        response.setHeader(HEADER, requestId)
        MDC.put(REQUEST_ID_MDC_KEY, requestId)
        var failed = false
        try {
            chain.doFilter(request, response)
        } catch (e: Exception) {
            failed = true
            throw e
        } finally {
            logCompleted(request, response, if (failed) 500 else response.status, started)
            MDC.remove(REQUEST_ID_MDC_KEY)
        }
    }

    private fun logCompleted(request: HttpServletRequest, response: HttpServletResponse, status: Int, started: Long) {
        val path = request.requestURI // 쿼리스트링 제외
        if (!shouldLogCompletion(path, status)) return
        var event = requestLog.atLevel(completionLevel(status))
            .setMessage("request completed")
            .addKeyValue("method", request.method)
            .addKeyValue("path", path)
            .addKeyValue("status", status)
            .addKeyValue("durationMs", Math.round((System.nanoTime() - started) / 100_000.0) / 10.0)
        request.getHeader(USER_ID_HEADER)?.takeIf { it.isNotBlank() }?.let { event = event.addKeyValue("userId", it) }
        response.getHeader(TileController.X_CACHE)?.let { event = event.addKeyValue("cache", it) }
        (request.getAttribute(STRATEGY_ATTRIBUTE) as? String)?.let { event = event.addKeyValue("strategy", it) }
        event.log()
    }

    companion object {
        const val HEADER = "X-Request-Id"
        const val ATTRIBUTE = "requestId"
        const val USER_ID_HEADER = "X-User-Id"

        /** 추천 컨트롤러가 응답 strategy 를 넣는 요청 속성 (요청 완료 로그의 `strategy`). */
        const val STRATEGY_ATTRIBUTE = "recommendStrategy"
    }
}

private val SILENT_PREFIXES = listOf("/health/", "/actuator/")

/** 헬스체크·Actuator 의 2xx 는 요청 수·p95 를 왜곡하므로 남기지 않는다. 2xx 가 아니면 남긴다. */
internal fun shouldLogCompletion(path: String, status: Int): Boolean =
    !(status in 200..299 && SILENT_PREFIXES.any { path.startsWith(it) })

internal fun completionLevel(status: Int): Level = if (status >= 500) Level.ERROR else Level.INFO
