package com.example.seoul_restaurant_recsys_place.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** spec/features/place-recommend-sample.md 인수 조건 1~5 */
class SpreadSampleTest {

    @Test
    fun `ALL 이 상한 이상이고 SIXTEENTH 가 상한 아래면 SIXTEENTH 를 고른다`() {
        val counts = mapOf(SpreadSample.ALL to 20_000, SpreadSample.SIXTEENTH to 1_250)

        assertEquals(SpreadSample.SIXTEENTH, SpreadSample.choose { counts.getValue(it) })
    }

    @Test
    fun `ALL 이 상한보다 하나 적으면 ALL 이다`() {
        assertEquals(SpreadSample.ALL, SpreadSample.choose { SpreadSample.CAP - 1 })
    }

    @Test
    fun `모든 단계가 상한 이상이면 SIXTY_FOURTH 다`() {
        assertEquals(SpreadSample.SIXTY_FOURTH, SpreadSample.choose { SpreadSample.CAP })
    }

    @Test
    fun `상한 아래 단계를 찾으면 뒤 단계는 세지 않는다`() {
        val counted = mutableListOf<SpreadSample>()

        SpreadSample.choose { counted += it; 10 }

        assertEquals(listOf(SpreadSample.ALL), counted)
    }

    @Test
    fun `단계 조건은 sample_bucket 상한이다`() {
        assertEquals(listOf(64, 4, 1), SpreadSample.entries.map { it.maxBucket })
    }

    @Test
    fun `sampleBucket 은 scatterKey 위 6비트이고 0 에서 63 사이다`() {
        val ids = listOf(1L, 2L, 627_342L, 3_474_701_544L, 4_294_967_296L + 7, Long.MAX_VALUE)

        ids.forEach { id ->
            assertEquals((SpreadGrid.scatterKey(id) / 67_108_864L).toInt(), SpreadGrid.sampleBucket(id))
            assertTrue(SpreadGrid.sampleBucket(id) in 0..63)
        }
        assertEquals(64, (1L..20_000L).map { SpreadGrid.sampleBucket(it) }.toSet().size)
    }
}
