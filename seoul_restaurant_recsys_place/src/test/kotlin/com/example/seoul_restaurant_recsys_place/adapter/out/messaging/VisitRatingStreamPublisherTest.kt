package com.example.seoul_restaurant_recsys_place.adapter.out.messaging

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.VisitRatingChanged
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import com.example.seoul_restaurant_recsys_place.support.kv
import com.networknt.schema.SchemaRegistry
import com.networknt.schema.SpecificationVersion
import org.junit.jupiter.api.BeforeEach
import org.slf4j.MDC
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.beans.factory.annotation.Qualifier
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.data.redis.connection.stream.StreamOffset
import org.springframework.data.redis.core.StringRedisTemplate
import org.testcontainers.containers.GenericContainer
import tools.jackson.databind.json.JsonMapper
import java.nio.file.Path
import java.time.Duration
import java.time.Instant
import java.util.UUID
import kotlin.io.path.readText
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Redis(Testcontainers) 스트림 `place.visit-rating-changed`에 실제로 XADD 한 결과를 읽어 확인한다. */
@SpringBootTest
@Import(TestcontainersConfig::class)
class VisitRatingStreamPublisherTest {

    @Autowired
    lateinit var publisher: VisitRatingStreamPublisher

    @Autowired
    lateinit var redis: StringRedisTemplate

    @Autowired
    @Qualifier("redis")
    lateinit var redisContainer: GenericContainer<*>

    @Autowired
    lateinit var jsonMapper: JsonMapper

    private val schema = SchemaRegistry.withDefaultDialect(SpecificationVersion.DRAFT_2020_12)
        .getSchema(Path.of("../contracts/events/place.visit-rating-changed.json").readText())

    private fun event(rating: Int? = 5) = VisitRatingChanged(
        eventId = UUID.randomUUID(),
        occurredAt = Instant.parse("2026-11-16T03:12:45.123456Z"),
        userId = 42,
        restaurantId = 913,
        rating = rating,
    )

    private fun entries() = redis.opsForStream<String, String>()
        .read(StreamOffset.fromStart(VisitRatingStreamPublisher.STREAM)).orEmpty()

    @BeforeEach
    fun clean() {
        redis.delete(VisitRatingStreamPublisher.STREAM)
    }

    @Test
    fun `엔트리 1개, 필드는 payload 하나이고 계약 스키마를 통과하며 requestId는 MDC 값이다`() {
        val event = event()
        MDC.put(REQUEST_ID_MDC_KEY, "gw-1")
        try {
            publisher.publish(event)
        } finally {
            MDC.remove(REQUEST_ID_MDC_KEY)
        }

        val entry = entries().single()
        assertEquals(setOf("payload"), entry.value.keys)
        val value = jsonMapper.readTree(entry.value["payload"])
        assertEquals(emptyList(), schema.validate(value).map { it.toString() })
        assertEquals("gw-1", value.get("requestId").stringValue())
        assertEquals(event.eventId.toString(), value.get("eventId").stringValue())
        assertFalse(value.has("reviewId"))
        assertEquals(42, value.get("userId").intValue())
        assertEquals(913, value.get("restaurantId").intValue())
        assertEquals(5, value.get("rating").intValue())
        assertFalse(value.has("content"))
        val occurredAt = value.get("occurredAt").stringValue()
        assertTrue(Regex("""\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z""").matches(occurredAt), occurredAt)
        assertEquals(event.occurredAt, Instant.parse(occurredAt))
    }

    @Test
    fun `스키마 검증기는 계약 위반을 잡는다 (검증 자체의 확인)`() {
        val invalid = jsonMapper.readTree("""{"eventId":"x","occurredAt":"2026-11-16T03:12:45Z","userId":0,"restaurantId":913,"rating":6}""")

        assertFalse(schema.validate(invalid).isEmpty())
    }

    @Test
    fun `일기가 모두 지워진 이벤트는 rating이 JSON null이고 계약을 통과한다`() {
        publisher.publish(event(rating = null))

        val value = jsonMapper.readTree(entries().single().value["payload"])
        assertTrue(value.has("rating") && value.get("rating").isNull)
        assertEquals(emptyList(), schema.validate(value).map { it.toString() })
    }

    @Test
    fun `계약의 예시 두 개는 스키마를 통과한다`() {
        val contract = jsonMapper.readTree(Path.of("../contracts/events/place.visit-rating-changed.json").readText())
        val examples = contract.get("examples")
        assertEquals(2, examples.size())
        (0 until examples.size()).forEach { i -> assertEquals(emptyList(), schema.validate(examples.get(i)).map { it.toString() }) }
    }

    @Test
    fun `MDC에 requestId가 없으면 payload에 requestId가 없다`() {
        publisher.publish(event())

        val value = jsonMapper.readTree(entries().single().value["payload"])
        assertFalse(value.has("requestId"))
        assertEquals(emptyList(), schema.validate(value).map { it.toString() })
    }

    @Test
    fun `stream-max-len=100이면 1000건 발행 뒤 XLEN이 100 이상 300 이하다`() {
        val capped = VisitRatingStreamPublisher(redis, jsonMapper, streamMaxLen = 100)

        repeat(1000) { capped.publish(event()) }

        val length = redis.opsForStream<String, String>().size(VisitRatingStreamPublisher.STREAM)!!
        println("XLEN after 1000 publishes with MAXLEN ~ 100: $length")
        assertTrue(length in 100..300, "XLEN=$length")
    }

    @Test
    fun `Redis가 멈추면 예외 없이 0점5초 안에 반환하고 WARN에 eventId, userId, restaurantId, reason을 남긴다`() {
        publisher.publish(event()) // 연결을 먼저 맺어 둔다
        val docker = redisContainer.dockerClient
        val event = event()
        docker.pauseContainerCmd(redisContainer.containerId).exec()
        try {
            LogCapture(VisitRatingStreamPublisher::class.java).use { logs ->
                val started = System.nanoTime()
                publisher.publish(event)
                val elapsed = Duration.ofNanos(System.nanoTime() - started)

                println("publish (paused redis) took ${elapsed.toMillis()} ms")
                assertTrue(elapsed < Duration.ofMillis(500), "took $elapsed")
                val warn = logs.withMessage("visit rating event publish failed").single()
                assertEquals("WARN", warn.level.toString())
                assertEquals(event.eventId.toString(), warn.kv("eventId").toString())
                assertEquals(event.userId, warn.kv("userId"))
                assertEquals(event.restaurantId, warn.kv("restaurantId"))
                assertTrue((warn.kv("reason") as String).isNotBlank())
            }
        } finally {
            docker.unpauseContainerCmd(redisContainer.containerId).exec()
        }
    }
}
