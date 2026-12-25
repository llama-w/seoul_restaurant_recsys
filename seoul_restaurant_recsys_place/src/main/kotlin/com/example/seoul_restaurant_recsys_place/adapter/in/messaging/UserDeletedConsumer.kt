package com.example.seoul_restaurant_recsys_place.adapter.`in`.messaging

import com.example.seoul_restaurant_recsys_place.application.port.`in`.DeleteUserDataUseCase
import com.example.seoul_restaurant_recsys_place.config.REQUEST_ID_MDC_KEY
import com.example.seoul_restaurant_recsys_place.domain.UserDeleted
import org.slf4j.LoggerFactory
import org.slf4j.MDC
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.data.redis.connection.stream.Consumer
import org.springframework.data.redis.connection.stream.MapRecord
import org.springframework.data.redis.connection.stream.ReadOffset
import org.springframework.data.redis.connection.stream.StreamOffset
import org.springframework.data.redis.connection.stream.StreamReadOptions
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.scheduling.annotation.Scheduled
import org.springframework.stereotype.Component
import tools.jackson.databind.json.JsonMapper
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.util.UUID

/**
 * `auth.user-deleted` 소비 (계약: contracts/events/auth.user-deleted.json, spec/features/auth-account-deletion.md).
 * 처리에 성공해야 확인(XACK)한다. 실패한 이벤트는 버리지 않고 PEL 에 남겨 [RETRY_INTERVAL]마다 다시 한다.
 * Redis 명령 타임아웃이 200ms 라 블로킹 읽기 대신 주기적으로 읽는다. place 는 한 대라 소비자 이름이 고정이다.
 */
@Component
class UserDeletedConsumer(
    private val redis: StringRedisTemplate,
    private val jsonMapper: JsonMapper,
    private val deleteUserData: DeleteUserDataUseCase,
    private val stream: String,
    private val clock: () -> Instant,
) {

    @Autowired
    constructor(redis: StringRedisTemplate, jsonMapper: JsonMapper, deleteUserData: DeleteUserDataUseCase) :
        this(redis, jsonMapper, deleteUserData, STREAM, Instant::now)

    private val log = LoggerFactory.getLogger(javaClass)
    private var groupReady = false
    private var nextRetry = Instant.MIN

    @Scheduled(fixedDelay = 1000)
    fun poll() {
        try {
            ensureGroup()
            if (clock() >= nextRetry) {
                readPending() // 기동 직후에는 직전 실행이 확인하지 못한 이벤트
                nextRetry = clock() + RETRY_INTERVAL
            }
            readNew()
        } catch (e: Exception) {
            groupReady = false // Redis 가 데이터를 잃었으면 그룹부터 다시 만든다
            log.atWarn()
                .setMessage("user deletion stream unavailable")
                .addKeyValue("reason", reasonOf(e))
                .log()
        }
    }

    private fun ensureGroup() {
        if (groupReady) return
        try {
            redis.opsForStream<String, String>().createGroup(stream, ReadOffset.from("0"), GROUP) // MKSTREAM
        } catch (e: Exception) {
            if (generateSequence<Throwable>(e) { it.cause }.none { it.message.orEmpty().contains("BUSYGROUP") }) throw e
        }
        groupReady = true
    }

    private fun readPending() {
        var after = "0"
        while (true) {
            val records = read(ReadOffset.from(after))
            if (records.isEmpty()) return
            records.forEach(::handle)
            after = records.last().id.value
        }
    }

    private fun readNew() {
        while (true) {
            val records = read(ReadOffset.lastConsumed())
            if (records.isEmpty()) return
            records.forEach(::handle)
        }
    }

    private fun read(offset: ReadOffset): List<MapRecord<String, String, String>> =
        redis.opsForStream<String, String>().read(
            Consumer.from(GROUP, CONSUMER),
            StreamReadOptions.empty().count(BATCH),
            StreamOffset.create(stream, offset),
        ).orEmpty()

    private fun handle(record: MapRecord<String, String, String>) {
        val event = try {
            parse(record.value["payload"])
        } catch (e: Exception) {
            log.atError()
                .setMessage("user deletion failed")
                .addKeyValue("streamId", record.id.value)
                .addKeyValue("reason", "poison")
                .log()
            ack(record)
            return
        }
        event.requestId?.let { MDC.put(REQUEST_ID_MDC_KEY, it) }
        try {
            if (deleted(event, record)) ack(record)
        } finally {
            MDC.remove(REQUEST_ID_MDC_KEY)
        }
    }

    private fun deleted(event: UserDeleted, record: MapRecord<String, String, String>): Boolean = try {
        deleteUserData.delete(event.userId)
        log.atInfo()
            .setMessage("user data deleted")
            .addKeyValue("eventId", event.eventId.toString())
            .addKeyValue("userId", event.userId)
            .addKeyValue("lagMs", Duration.between(event.occurredAt, clock()).toMillis())
            .log()
        true
    } catch (e: Exception) {
        log.atError()
            .setMessage("user deletion failed")
            .addKeyValue("eventId", event.eventId.toString())
            .addKeyValue("userId", event.userId)
            .addKeyValue("streamId", record.id.value)
            .addKeyValue("reason", reasonOf(e))
            .setCause(e)
            .log()
        false
    }

    private fun ack(record: MapRecord<String, String, String>) {
        redis.opsForStream<String, String>().acknowledge(stream, GROUP, record.id)
    }

    private fun parse(payload: String?): UserDeleted {
        val json = jsonMapper.readTree(requireNotNull(payload) { "payload 가 없다" })
        val userId = json["userId"]
        require(userId != null && userId.isIntegralNumber && userId.longValue() > 0) { "userId 가 올바르지 않다" }
        return UserDeleted(
            eventId = UUID.fromString(json["eventId"].stringValue()),
            occurredAt = OffsetDateTime.parse(json["occurredAt"].stringValue()).toInstant(),
            userId = userId.longValue(),
            requestId = json["requestId"]?.stringValue(),
        )
    }

    private fun reasonOf(e: Throwable) =
        generateSequence(e) { it.cause }.last().let { "${it.javaClass.simpleName}: ${it.message}" }

    companion object {
        const val STREAM = "auth.user-deleted"
        private const val GROUP = "place"
        private const val CONSUMER = "place-1"
        private const val BATCH = 10L
        private val RETRY_INTERVAL: Duration = Duration.ofSeconds(60)
    }
}
