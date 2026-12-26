package com.example.seoul_restaurant_recsys_place.adapter.`in`.messaging

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.application.port.`in`.DeleteUserDataUseCase
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import com.example.seoul_restaurant_recsys_place.support.kv
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.data.redis.connection.stream.Consumer
import org.springframework.data.redis.connection.stream.ReadOffset
import org.springframework.data.redis.connection.stream.StreamOffset
import org.springframework.data.redis.core.StringRedisTemplate
import tools.jackson.databind.json.JsonMapper
import java.nio.file.Path
import java.time.Duration
import java.time.Instant
import kotlin.io.path.readText
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 자동 폴링과 섞이지 않게 별도 스트림에서 poll() 을 직접 부른다. */
@SpringBootTest
@Import(TestcontainersConfig::class)
class UserDeletedConsumerTest {

    private val stream = "test.user-deleted"

    @Autowired
    lateinit var redis: StringRedisTemplate

    @Autowired
    lateinit var jsonMapper: JsonMapper

    private val deleted = mutableListOf<Long>()
    private val failing = mutableSetOf<Long>()
    private val useCase = DeleteUserDataUseCase { userId ->
        if (userId in failing) error("bug")
        deleted += userId
    }
    private var now = Instant.parse("2026-12-24T01:00:05Z")

    private fun consumer() = UserDeletedConsumer(redis, jsonMapper, useCase, stream, clock = { now })

    @BeforeEach
    fun clean() {
        redis.delete(stream)
    }

    private fun publish(payload: String) {
        redis.opsForStream<String, String>().add(stream, mapOf("payload" to payload))
    }

    private fun publishUser(userId: Long) =
        publish("""{"eventId":"0f8b2f5e-3c41-4a55-9d0e-6f1f0f6f7a11","occurredAt":"2026-12-24T01:00:00Z","userId":$userId,"requestId":"r-$userId"}""")

    private fun pending() = redis.opsForStream<String, String>().pending(stream, "place")!!.totalPendingMessages

    @Test
    fun `계약 예시를 처리하고 확인하며 로그에 requestId와 lagMs를 남긴다`() {
        val example = jsonMapper.readTree(Path.of("../contracts/events/auth.user-deleted.json").readText())["examples"][0]
        publish(example.toString())

        LogCapture(UserDeletedConsumer::class.java).use { logs ->
            consumer().poll()

            val log = logs.withMessage("user data deleted").single()
            assertEquals("gw-1", log.mdcPropertyMap["requestId"])
            assertEquals(42L, log.kv("userId"))
            assertEquals(5000L, log.kv("lagMs"))
        }
        assertEquals(listOf(42L), deleted)
        assertEquals(0, pending())
    }

    @Test
    fun `그룹이 생기기 전의 이벤트와 여러 건을 한 번에 처리하고 다시 폴링하면 아무 일도 없다`() {
        (1L..25L).forEach(::publishUser)
        val consumer = consumer()

        consumer.poll()
        consumer.poll()

        assertEquals((1L..25L).toList(), deleted)
    }

    @Test
    fun `실패한 이벤트는 확인하지 않고 다음을 처리하며 60초 뒤 다시 해서 성공한다`() {
        failing += 1
        publishUser(1)
        publishUser(2)
        val consumer = consumer()

        LogCapture(UserDeletedConsumer::class.java).use { logs ->
            consumer.poll()
            assertEquals("ERROR", logs.withMessage("user deletion failed").single().level.toString())
        }
        assertEquals(listOf(2L), deleted)
        assertEquals(1, pending())

        failing.clear()
        consumer.poll()
        assertEquals(listOf(2L), deleted)

        now += Duration.ofSeconds(61)
        consumer.poll()
        assertEquals(listOf(2L, 1L), deleted)
        assertEquals(0, pending())
    }

    @Test
    fun `직전 실행이 읽고 확인하지 못한 이벤트를 기동 때 먼저 처리한다`() {
        consumer().poll()
        publishUser(1)
        redis.opsForStream<String, String>()
            .read(Consumer.from("place", "place-1"), StreamOffset.create(stream, ReadOffset.lastConsumed()))
        publishUser(2)

        consumer().poll()

        assertEquals(listOf(1L, 2L), deleted)
        assertEquals(0, pending())
    }

    @Test
    fun `읽을 수 없는 이벤트는 ERROR를 남기고 확인한다`() {
        listOf("not json", "{}", """{"eventId":"x","occurredAt":"2026-12-24T01:00:00Z","userId":1}""").forEach(::publish)
        publish("""{"eventId":"0f8b2f5e-3c41-4a55-9d0e-6f1f0f6f7a11","occurredAt":"2026-12-24T01:00:00Z","userId":0}""")
        publishUser(3)

        LogCapture(UserDeletedConsumer::class.java).use { logs ->
            consumer().poll()
            assertEquals(4, logs.withMessage("user deletion failed").count { it.kv("reason") == "poison" })
        }
        assertEquals(listOf(3L), deleted)
        assertEquals(0, pending())
    }

    @Test
    fun `스트림이 통째로 사라져도 그룹을 다시 만들어 이어서 처리한다`() {
        val consumer = consumer()
        consumer.poll()
        redis.delete(stream)
        publishUser(1)

        consumer.poll()
        consumer.poll()

        assertTrue(1L in deleted)
    }
}
