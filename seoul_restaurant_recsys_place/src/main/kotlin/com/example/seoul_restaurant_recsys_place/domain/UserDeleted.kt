package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import java.util.UUID

/** 탈퇴 이벤트 (계약: contracts/events/auth.user-deleted.json). */
data class UserDeleted(val eventId: UUID, val occurredAt: Instant, val userId: Long, val requestId: String?)
