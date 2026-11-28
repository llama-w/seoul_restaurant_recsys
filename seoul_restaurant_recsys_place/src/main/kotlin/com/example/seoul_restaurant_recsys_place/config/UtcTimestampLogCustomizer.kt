package com.example.seoul_restaurant_recsys_place.config

import ch.qos.logback.classic.spi.ILoggingEvent
import org.springframework.boot.json.JsonWriter
import org.springframework.boot.logging.structured.StructuredLoggingJsonMembersCustomizer
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * 구조화 로그(logstash)의 `@timestamp`는 JVM 시간대·마이크로초로 나온다. 규약(UTC, 밀리초, `Z`)에 맞춘
 * `timestamp`를 대신 싣는다 (`@timestamp`는 설정의 exclude 로 뺀다). `logging.structured.json.customizer`로 등록.
 */
class UtcTimestampLogCustomizer : StructuredLoggingJsonMembersCustomizer<ILoggingEvent> {

    override fun customize(members: JsonWriter.Members<ILoggingEvent>) {
        members.add("timestamp") { event -> FORMAT.format(event.instant) }
    }

    companion object {
        val FORMAT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
    }
}
