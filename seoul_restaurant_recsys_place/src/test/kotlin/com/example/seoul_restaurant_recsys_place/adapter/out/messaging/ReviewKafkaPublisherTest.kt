package com.example.seoul_restaurant_recsys_place.adapter.out.messaging

import ch.qos.logback.classic.Level
import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.ReviewCreated
import com.networknt.schema.SchemaRegistry
import com.networknt.schema.SpecificationVersion
import org.apache.kafka.clients.consumer.ConsumerConfig
import org.apache.kafka.clients.consumer.ConsumerRecord
import org.apache.kafka.clients.consumer.KafkaConsumer
import org.apache.kafka.clients.producer.ProducerConfig
import org.apache.kafka.common.serialization.StringDeserializer
import org.apache.kafka.common.serialization.StringSerializer
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.kafka.autoconfigure.KafkaConnectionDetails
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.kafka.core.DefaultKafkaProducerFactory
import org.springframework.kafka.core.KafkaTemplate
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import java.nio.file.Path
import java.time.Duration
import java.time.Instant
import java.util.UUID
import kotlin.io.path.readText
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@SpringBootTest
@Import(TestcontainersConfig::class)
class ReviewKafkaPublisherTest {

    @Autowired
    lateinit var publisher: ReviewKafkaPublisher

    @Autowired
    lateinit var jsonMapper: JsonMapper

    // @ServiceConnection의 주소는 속성이 아니라 연결 정보 빈에 있다 (application.yaml 기본값은 compose Kafka)
    @Autowired
    lateinit var kafkaConnectionDetails: KafkaConnectionDetails

    private val schema = SchemaRegistry.withDefaultDialect(SpecificationVersion.DRAFT_2020_12)
        .getSchema(Path.of("../contracts/events/place.review-created.json").readText())

    private fun event(userId: Long = 42) = ReviewCreated(
        eventId = UUID.randomUUID(),
        occurredAt = Instant.parse("2026-11-16T03:12:45.123456Z"),
        reviewId = 17,
        userId = userId,
        restaurantId = 913,
        rating = 5,
    )

    /** 토픽 처음부터 읽어 eventId가 일치하는 레코드를 찾는다. */
    private fun consume(eventId: UUID): ConsumerRecord<String, String> {
        val consumer = KafkaConsumer<String, String>(
            mapOf(
                ConsumerConfig.BOOTSTRAP_SERVERS_CONFIG to kafkaConnectionDetails.bootstrapServers.joinToString(","),
                ConsumerConfig.GROUP_ID_CONFIG to "test-${UUID.randomUUID()}",
                ConsumerConfig.AUTO_OFFSET_RESET_CONFIG to "earliest",
                ConsumerConfig.KEY_DESERIALIZER_CLASS_CONFIG to StringDeserializer::class.java,
                ConsumerConfig.VALUE_DESERIALIZER_CLASS_CONFIG to StringDeserializer::class.java,
            ),
        )
        consumer.use {
            it.subscribe(listOf(ReviewKafkaPublisher.TOPIC))
            val deadline = System.nanoTime() + Duration.ofSeconds(20).toNanos()
            while (System.nanoTime() < deadline) {
                it.poll(Duration.ofMillis(500)).firstOrNull { record -> record.value().contains(eventId.toString()) }
                    ?.let { record -> return record }
            }
        }
        error("event $eventId not consumed")
    }

    @Test
    fun `키는 userId 문자열이고 값은 계약 스키마를 통과한다`() {
        val event = event(userId = 42)

        publisher.publish(event)

        val record = consume(event.eventId)
        assertEquals("42", record.key())
        val value = jsonMapper.readTree(record.value())
        assertEquals(emptyList(), schema.validate(value).map { it.toString() })
        assertEquals(event.eventId.toString(), value.get("eventId").stringValue())
        assertEquals(17, value.get("reviewId").intValue())
        assertEquals(42, value.get("userId").intValue())
        assertEquals(913, value.get("restaurantId").intValue())
        assertEquals(5, value.get("rating").intValue())
        // occurredAt: UTC date-time (스키마 format은 주석 수준이라 직접 단언)
        val occurredAt = value.get("occurredAt").stringValue()
        assertTrue(Regex("""\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z""").matches(occurredAt), occurredAt)
        assertEquals(event.occurredAt, Instant.parse(occurredAt))
    }

    @Test
    fun `스키마 검증기는 계약 위반을 잡는다 (검증 자체의 확인)`() {
        val invalid = jsonMapper.readTree("""{"eventId":"x","occurredAt":"2026-11-16T03:12:45Z","reviewId":17,"userId":0,"restaurantId":913,"rating":6}""")

        assertFalse(schema.validate(invalid).isEmpty())
    }

    @Test
    fun `값에는 content가 없고 requestId는 MDC 값이다`() {
        val event = event()
        MDC.put(REQUEST_ID_MDC_KEY, "gw-test-1")
        try {
            publisher.publish(event)
        } finally {
            MDC.remove(REQUEST_ID_MDC_KEY)
        }

        val value = jsonMapper.readTree(consume(event.eventId).value())
        assertFalse(value.has("content"))
        assertEquals("gw-test-1", value.get("requestId").stringValue())
    }

    @Test
    fun `MDC에 requestId가 없으면 값에 requestId를 싣지 않는다`() {
        val event = event()

        publisher.publish(event)

        val value = jsonMapper.readTree(consume(event.eventId).value())
        assertFalse(value.has("requestId"))
        assertEquals(emptyList(), schema.validate(value).map { it.toString() })
    }

    @Test
    fun `브로커에 연결할 수 없으면 약 2초 안에 반환하고 예외 없이 WARN에 eventId를 남긴다`() {
        val closedPort = ServerSocket(0).use { it.localPort }
        val template = KafkaTemplate(
            DefaultKafkaProducerFactory<String, String>(
                mapOf(
                    ProducerConfig.BOOTSTRAP_SERVERS_CONFIG to "127.0.0.1:$closedPort",
                    ProducerConfig.KEY_SERIALIZER_CLASS_CONFIG to StringSerializer::class.java,
                    ProducerConfig.VALUE_SERIALIZER_CLASS_CONFIG to StringSerializer::class.java,
                    ProducerConfig.MAX_BLOCK_MS_CONFIG to 2000,
                    ProducerConfig.DELIVERY_TIMEOUT_MS_CONFIG to 10000,
                    ProducerConfig.REQUEST_TIMEOUT_MS_CONFIG to 5000,
                ),
            ),
        )
        val unreachable = ReviewKafkaPublisher(template, jsonMapper)
        val logger = LoggerFactory.getLogger(ReviewKafkaPublisher::class.java) as Logger
        val appender = ListAppender<ILoggingEvent>().apply { start() }
        logger.addAppender(appender)
        val event = event()
        try {
            val started = System.nanoTime()
            MDC.put(REQUEST_ID_MDC_KEY, "gw-unreachable")
            try {
                unreachable.publish(event)
            } finally {
                MDC.remove(REQUEST_ID_MDC_KEY)
            }
            val elapsed = Duration.ofNanos(System.nanoTime() - started)

            assertTrue(elapsed < Duration.ofMillis(3500), "publish took $elapsed")
            val warn = appender.list.firstOrNull { it.level == Level.WARN }
            assertTrue(warn != null, appender.list.toString())
            assertEquals("review event publish failed", warn.message)
            val kv = warn.keyValuePairs.associate { it.key to it.value }
            assertEquals(event.eventId.toString(), kv["eventId"].toString())
            assertEquals(event.reviewId, kv["reviewId"])
            // 콜백은 프로듀서 스레드에서 돌지만 발행 요청의 requestId 를 MDC 로 다시 싣는다
            assertEquals("gw-unreachable", warn.mdcPropertyMap[REQUEST_ID_MDC_KEY])
        } finally {
            logger.detachAppender(appender)
            template.destroy()
        }
    }
}
