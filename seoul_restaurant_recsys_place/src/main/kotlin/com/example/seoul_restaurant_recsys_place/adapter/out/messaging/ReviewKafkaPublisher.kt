package com.example.seoul_restaurant_recsys_place.adapter.out.messaging

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.kafka.core.KafkaTemplate
import org.springframework.stereotype.Component
import tools.jackson.databind.json.JsonMapper

/**
 * `place.review-created` 발행 (계약: contracts/events/place.review-created.json). 키 = userId 십진 문자열.
 * 응답을 기다리지 않는다. 실패(브로커 다운, 타임아웃)는 WARN 로그로 남기고 삼킨다.
 */
@Component
class ReviewKafkaPublisher(
    private val kafkaTemplate: KafkaTemplate<String, String>,
    private val jsonMapper: JsonMapper,
) : ReviewEventPublisher {

    private val log = LoggerFactory.getLogger(javaClass)

    override fun publish(event: ReviewCreated) {
        // 요청 스레드에서 MDC를 읽는다 (전송 완료 콜백은 프로듀서 스레드에서 돈다)
        val requestId = MDC.get(REQUEST_ID_MDC_KEY)
        try {
            kafkaTemplate.send(TOPIC, event.userId.toString(), toJson(event, requestId))
                .whenComplete { _, e -> if (e != null) withRequestId(requestId) { warn(event, e) } }
        } catch (e: Exception) {
            warn(event, e)
        }
    }

    private fun toJson(event: ReviewCreated, requestId: String?): String {
        val value = linkedMapOf<String, Any>(
            "eventId" to event.eventId.toString(),
            "occurredAt" to event.occurredAt.toString(),
            "reviewId" to event.reviewId,
            "userId" to event.userId,
            "restaurantId" to event.restaurantId,
            "rating" to event.rating,
        )
        requestId?.let { value["requestId"] = it }
        return jsonMapper.writeValueAsString(value)
    }

    private fun warn(event: ReviewCreated, e: Throwable) {
        log.atWarn()
            .setMessage("review event publish failed")
            .addKeyValue("eventId", event.eventId.toString())
            .addKeyValue("reviewId", event.reviewId)
            .addKeyValue("reason", generateSequence(e) { it.cause }.last().let { "${it.javaClass.simpleName}: ${it.message}" })
            .log()
    }

    /** 전송 완료 콜백은 프로듀서 스레드라 MDC 가 비어 있다. 발행 요청의 requestId 를 그동안만 다시 싣는다. */
    private inline fun withRequestId(requestId: String?, block: () -> Unit) {
        if (requestId == null || MDC.get(REQUEST_ID_MDC_KEY) != null) return block()
        MDC.putCloseable(REQUEST_ID_MDC_KEY, requestId).use { block() }
    }

    companion object {
        const val TOPIC = "place.review-created"
    }
}
