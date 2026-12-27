package com.example.seoul_restaurant_recsys_place.config

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import org.slf4j.LoggerFactory
import org.springframework.boot.context.event.ApplicationReadyEvent
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

/**
 * 서버가 뜬 뒤 첫 추천 요청이 약 2초 걸려서(2026-12-27 측정), 뜰 때 후보 조회를 한 번 미리 돌린다.
 * 별도 스레드라 실패하거나 멈춰도 서버 시작을 막지 않는다 (spec/features/place-recommend-sample.md).
 */
@Component
class PlaceQueryWarmup(private val placeQueryPort: PlaceQueryPort) {

    /** 별도 데몬 스레드에서 돌린다. DB 가 느리거나 멈춰도 서버 시작(준비 완료)을 막지 않는다. */
    @EventListener(ApplicationReadyEvent::class)
    fun warmUp(): Thread =
        Thread({ runOnce() }, "place-query-warmup").apply {
            isDaemon = true
            start()
        }

    fun runOnce() {
        try {
            placeQueryPort.findActiveInBbox(SEOUL, null, WARMUP_LIMIT, nearCenterFirst = true, spreadOverGrid = true)
        } catch (e: Exception) {
            log.atWarn().setMessage("place query warmup failed").addKeyValue("cause", e.message).log()
        }
    }

    companion object {
        val SEOUL = BoundingBox(126.76, 37.41, 127.19, 37.71)
        private const val WARMUP_LIMIT = 200
        private val log = LoggerFactory.getLogger(PlaceQueryWarmup::class.java)
    }
}
