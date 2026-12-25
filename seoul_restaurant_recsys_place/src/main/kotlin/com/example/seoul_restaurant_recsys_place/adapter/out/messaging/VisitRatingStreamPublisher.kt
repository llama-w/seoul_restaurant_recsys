package com.example.seoul_restaurant_recsys_place.adapter.out.messaging

import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.beans.factory.annotation.Value
import org.springframework.data.redis.connection.RedisStreamCommands.XAddOptions
import org.springframework.data.redis.connection.stream.StreamRecords
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.stereotype.Component
import tools.jackson.databind.json.JsonMapper

/**
 * `place.visit-rating-changed` 발행 (계약: contracts/events/place.visit-rating-changed.json).
 * Redis 스트림에 `XADD place.visit-rating-changed MAXLEN ~ <streamMaxLen> * payload <json>` 를 동기로 한 번 보낸다.
 * 실패(Redis 다운, 명령 타임아웃 `spring.data.redis.timeout`)는 WARN 로그로 남기고 삼킨다.
 */
@Component
class VisitRatingStreamPublisher(
    private val redis: StringRedisTemplate,
    private val jsonMapper: JsonMapper,
    @Value("\${place.events.stream-max-len:10000}") private val streamMaxLen: Long,
) : ReviewEventPublisher {

    private val log = LoggerFactory.getLogger(javaClass)

    override fun publish(event: VisitRatingChanged) {
        try {
            val record = StreamRecords.string(mapOf(PAYLOAD to toJson(event, MDC.get(REQUEST_ID_MDC_KEY)))).withStreamKey(STREAM)
            redis.opsForStream<String, String>().add(record, XAddOptions.maxlen(streamMaxLen).approximateTrimming(true))
        } catch (e: Exception) {
            warn(event, e)
        }
    }

    private fun toJson(event: VisitRatingChanged, requestId: String?): String {
        // rating 은 null 이어도 키를 싣는다 (계약의 필수 필드)
        val value = linkedMapOf<String, Any?>(
            "eventId" to event.eventId.toString(),
            "occurredAt" to event.occurredAt.toString(),
            "userId" to event.userId,
            "restaurantId" to event.restaurantId,
            "rating" to event.rating,
        )
        requestId?.let { value["requestId"] = it }
        return jsonMapper.writeValueAsString(value)
    }

    private fun warn(event: VisitRatingChanged, e: Throwable) {
        log.atWarn()
            .setMessage("visit rating event publish failed")
            .addKeyValue("eventId", event.eventId.toString())
            .addKeyValue("userId", event.userId)
            .addKeyValue("restaurantId", event.restaurantId)
            .addKeyValue("reason", generateSequence(e) { it.cause }.last().let { "${it.javaClass.simpleName}: ${it.message}" })
            .log()
    }

    companion object {
        const val STREAM = "place.visit-rating-changed"
        const val PAYLOAD = "payload"
    }
}
