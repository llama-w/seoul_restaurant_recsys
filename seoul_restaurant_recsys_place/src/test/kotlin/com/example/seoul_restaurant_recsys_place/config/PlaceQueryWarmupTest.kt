package com.example.seoul_restaurant_recsys_place.config

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** spec/features/place-recommend-sample.md 인수 조건 6 */
class PlaceQueryWarmupTest {

    private class RecordingPort(private val fail: Boolean, private val block: CountDownLatch? = null) : PlaceQueryPort {
        val calls = mutableListOf<Pair<BoundingBox, Boolean>>()

        override fun categoryExists(code: String) = true

        override fun findActiveInBbox(
            bbox: BoundingBox,
            categoryCode: String?,
            limit: Int,
            excludedRawCategories: Set<String>,
            onlyRawCategories: Set<String>?,
            nearCenterFirst: Boolean,
            spreadOverGrid: Boolean,
        ): List<PlaceSummary> {
            calls += bbox to spreadOverGrid
            block?.await()
            if (fail) error("DB 연결 실패")
            return emptyList()
        }
    }

    @Test
    fun `준비 실행은 서울 전체 범위로 칸 퍼뜨리기 조회를 한 번 한다`() {
        val port = RecordingPort(fail = false)

        PlaceQueryWarmup(port).runOnce()

        assertEquals(listOf(PlaceQueryWarmup.SEOUL to true), port.calls)
    }

    @Test
    fun `조회가 실패해도 예외가 밖으로 나가지 않는다`() {
        val port = RecordingPort(fail = true)

        PlaceQueryWarmup(port).runOnce()

        assertTrue(port.calls.size == 1)
    }

    @Test
    fun `조회가 멈춰도 warmUp 은 바로 돌아온다 (서버 시작을 막지 않는다)`() {
        val release = CountDownLatch(1)
        val port = RecordingPort(fail = false, block = release)

        val started = System.nanoTime()
        val thread = PlaceQueryWarmup(port).warmUp()
        val elapsedMs = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started)

        assertTrue(elapsedMs < 500, "warmUp 이 ${elapsedMs}ms 막혔다")
        assertTrue(thread.isDaemon)
        release.countDown()
        thread.join(2_000)
    }
}
