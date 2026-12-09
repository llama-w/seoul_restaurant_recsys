package com.example.seoul_restaurant_recsys_place.support

import ch.qos.logback.classic.Logger
import ch.qos.logback.classic.spi.ILoggingEvent
import ch.qos.logback.core.read.ListAppender
import org.slf4j.LoggerFactory

/** 한 로거의 이벤트를 모은다. 메시지·키-값·MDC 를 형식(JSON/텍스트)과 무관하게 검사하기 위해 쓴다. */
class LogCapture(type: Class<*>) : AutoCloseable {
    private val logger = LoggerFactory.getLogger(type) as Logger
    private val appender = ListAppender<ILoggingEvent>().apply { start() }

    init {
        logger.addAppender(appender)
    }

    val events: List<ILoggingEvent> get() = appender.list.toList()

    fun withMessage(message: String) = events.filter { it.message == message }

    override fun close() {
        logger.detachAppender(appender)
    }
}

fun ILoggingEvent.kv(key: String): Any? = keyValuePairs?.firstOrNull { it.key == key }?.value
