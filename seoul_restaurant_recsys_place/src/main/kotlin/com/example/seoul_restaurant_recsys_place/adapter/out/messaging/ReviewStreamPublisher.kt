package com.example.seoul_restaurant_recsys_place.adapter.out.messaging

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.beans.factory.annotation.Value
import org.springframework.data.redis.connection.RedisStreamCommands.XAddOptions
import org.springframework.data.redis.connection.stream.StreamRecords
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.stereotype.Component
import tools.jackson.databind.json.JsonMapper

/**
 * `place.review-created` 발행 (계약: contracts/events/place.review-created.json).
 * Redis 스트림에 `XADD place.review-created MAXLEN ~ <streamMaxLen> * payload <json>` 를 동기로 한 번 보낸다.
 * 실패(Redis 다운, 명령 타임아웃 `spring.data.redis.timeout`)는 WARN 로그로 남기고 삼킨다.
 */
@Component
class ReviewStreamPublisher(
    private val redis: StringRedisTemplate,
    private val jsonMapper: JsonMapper,
    @Value("\${place.events.stream-max-len:10000}") private val streamMaxLen: Long,
) : ReviewEventPublisher {

    private val log = LoggerFactory.getLogger(javaClass)

    override fun publish(event: ReviewCreated) {
        try {
            val record = StreamRecords.string(mapOf(PAYLOAD to toJson(event, MDC.get(REQUEST_ID_MDC_KEY)))).withStreamKey(STREAM)
            redis.opsForStream<String, String>().add(record, XAddOptions.maxlen(streamMaxLen).approximateTrimming(true))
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

    companion object {
        const val STREAM = "place.review-created"
        const val PAYLOAD = "payload"
    }
}
