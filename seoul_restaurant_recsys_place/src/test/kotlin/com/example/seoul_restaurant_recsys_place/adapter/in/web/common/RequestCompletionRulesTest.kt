package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class RequestCompletionRulesTest {

    @Test
    fun `헬스체크와 actuator의 2xx만 남기지 않는다`() {
        assertFalse(shouldLogCompletion("/health/ready", 200))
        assertFalse(shouldLogCompletion("/actuator/prometheus", 204))
        assertTrue(shouldLogCompletion("/health/ready", 503))
        assertTrue(shouldLogCompletion("/actuator/prometheus", 404))
        assertTrue(shouldLogCompletion("/api/v1/places", 200))
        assertTrue(shouldLogCompletion("/healthy", 200))
    }

    @Test
    fun `5xx는 ERROR, 그 밖은 INFO`() {
        assertEquals("ERROR", completionLevel(500).name)
        assertEquals("ERROR", completionLevel(503).name)
        assertEquals("INFO", completionLevel(404).name)
        assertEquals("INFO", completionLevel(200).name)
    }
}
