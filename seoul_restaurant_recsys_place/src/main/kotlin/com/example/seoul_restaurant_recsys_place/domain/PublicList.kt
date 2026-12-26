package com.example.seoul_restaurant_recsys_place.domain

import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Base64

/** 공개 맛집 리스트 (spec/features/place-public-lists.md). */

class InvalidSortException : RuntimeException("sort는 popular 또는 recent여야 합니다.")

class InvalidCursorException : RuntimeException("cursor가 올바르지 않습니다.")

class InvalidReportException(message: String) : RuntimeException(message)

class OwnListLikeException : RuntimeException("내 리스트에는 좋아요를 누를 수 없습니다.")

/** [placeCount]와 [categories](최근에 넣은 3곳까지의 업종)는 영업 중인 가게만 센다. [createdAt]이 "최신"의 기준이다. */
data class PublicList(
    val folderId: Long,
    val ownerId: Long,
    val name: String,
    val emoji: String,
    val likeCount: Int,
    val placeCount: Int,
    val categories: List<String>,
    val createdAt: Instant,
)

/** [liked]는 보는 사람이 로그인하지 않았으면 false. [places]는 영업 중인 가게만 넣은 순 최근부터. */
data class PublicListDetail(val list: PublicList, val places: List<PlaceSummary>, val liked: Boolean)

enum class PublicListSort {
    POPULAR,
    RECENT;

    val code: String get() = name.lowercase()

    companion object {
        fun of(raw: String?): PublicListSort =
            if (raw == null) POPULAR else entries.find { it.code == raw } ?: throw InvalidSortException()
    }
}

/** 앞 쪽 마지막 항목의 정렬 키. [likeCount]는 popular 정렬에서만 쓴다. */
data class PublicListCursor(val likeCount: Int, val createdAt: Instant, val folderId: Long) {

    /** `sort:likeCount:createdAt(µs):folderId`의 base64url. 클라이언트에게는 뜻 없는 문자열이다. */
    fun encode(sort: PublicListSort): String {
        val micros = ChronoUnit.MICROS.between(Instant.EPOCH, createdAt)
        val raw = "${sort.code}:$likeCount:$micros:$folderId"
        return Base64.getUrlEncoder().withoutPadding().encodeToString(raw.toByteArray())
    }

    companion object {
        fun decode(raw: String?, sort: PublicListSort): PublicListCursor? {
            if (raw == null) return null
            val parts = try {
                String(Base64.getUrlDecoder().decode(raw)).split(':')
            } catch (_: IllegalArgumentException) {
                throw InvalidCursorException()
            }
            if (parts.size != 4 || parts[0] != sort.code) throw InvalidCursorException()
            return PublicListCursor(
                likeCount = parts[1].toIntOrNull() ?: throw InvalidCursorException(),
                createdAt = Instant.EPOCH.plus(parts[2].toLongOrNull() ?: throw InvalidCursorException(), ChronoUnit.MICROS),
                folderId = parts[3].toLongOrNull() ?: throw InvalidCursorException(),
            )
        }
    }
}

enum class PopularTitle {
    EVERYONES_GOURMET,
    WEEKLY_TOP;

    companion object {
        const val EVERYONES_GOURMET_LIKES = 50
        const val WEEKLY_DAYS = 7
        const val WEEKLY_TOP_SIZE = 10
        const val WEEKLY_MIN_LIKES = 3

        fun of(totalLikes: Int, weeklyTop: Boolean): List<PopularTitle> = listOfNotNull(
            EVERYONES_GOURMET.takeIf { totalLikes >= EVERYONES_GOURMET_LIKES },
            WEEKLY_TOP.takeIf { weeklyTop },
        )
    }
}

object PublicLists {
    const val PAGE_SIZE = 20

    /** 이 수의 사람이 신고하면 둘러보기와 프로필에서 숨긴다. */
    const val REPORT_HIDE_COUNT = 3

    const val MAX_REPORT_REASON_LENGTH = 200
    private const val DEFAULT_NICKNAME = "맛집러"

    fun checkCanLike(ownerId: Long, userId: Long) {
        if (ownerId == userId) throw OwnListLikeException()
    }

    fun reportReason(raw: String?): String? {
        val reason = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        // NUL 은 Postgres 가 저장하지 못한다
        if ('\u0000' in reason) throw InvalidReportException("reason에 쓸 수 없는 문자가 있습니다.")
        // DB varchar 처럼 코드 포인트로 센다
        if (reason.codePointCount(0, reason.length) > MAX_REPORT_REASON_LENGTH) {
            throw InvalidReportException("reason은 ${MAX_REPORT_REASON_LENGTH}자까지입니다.")
        }
        return reason
    }

    fun nickname(found: String?): String = found ?: DEFAULT_NICKNAME
}
