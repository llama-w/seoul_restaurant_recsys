package com.example.seoul_restaurant_recsys_place.domain

import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.util.Base64

/** 일기 목록 커서. 순서는 visited_on DESC, id DESC. 문자열은 base64url(패딩 없음) of "yyyy-MM-dd:id". */
data class ReviewCursor(val visitedOn: LocalDate, val id: Long) {

    fun encode(): String = Base64.getUrlEncoder().withoutPadding().encodeToString("$visitedOn:$id".toByteArray())

    companion object {
        const val PAGE_SIZE = 20

        fun decode(raw: String?): ReviewCursor? {
            if (raw == null) return null
            val text = try {
                String(Base64.getUrlDecoder().decode(raw))
            } catch (_: IllegalArgumentException) {
                throw InvalidCursorException()
            }
            val parts = text.split(":")
            if (parts.size != 2) throw InvalidCursorException()
            val date = try {
                LocalDate.parse(parts[0])
            } catch (_: DateTimeParseException) {
                throw InvalidCursorException()
            }
            val id = parts[1].toLongOrNull()?.takeIf { it > 0 } ?: throw InvalidCursorException()
            return ReviewCursor(date, id)
        }
    }
}
