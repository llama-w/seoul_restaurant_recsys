package com.example.seoul_restaurant_recsys_place.domain

/** 즐겨찾기 폴더 (spec/features/place-bookmark-folders.md). */

class InvalidFolderException(message: String) : RuntimeException(message)

class FolderLimitException : RuntimeException("폴더는 ${BookmarkFolders.MAX_PER_USER}개까지 만들 수 있습니다.")

class FolderPlaceLimitException : RuntimeException("한 폴더에는 ${BookmarkFolders.MAX_PLACES}곳까지 넣을 수 있습니다.")

enum class FolderVisibility { PRIVATE, PUBLIC }

/** [placeCount]와 [categories](최근에 넣은 3곳까지의 업종)는 영업 중인 가게만 센다. */
data class BookmarkFolder(
    val id: Long,
    val name: String,
    val emoji: String,
    val visibility: FolderVisibility,
    val placeCount: Int,
    val categories: List<String>,
)

data class NewBookmarkFolder(val name: String, val emoji: String, val visibility: FolderVisibility) {
    companion object {
        fun of(name: String, emoji: String?, visibility: String?) = NewBookmarkFolder(
            name = BookmarkFolders.name(name),
            emoji = BookmarkFolders.emoji(emoji.orEmpty()),
            visibility = visibility?.let(BookmarkFolders::visibility) ?: FolderVisibility.PRIVATE,
        )
    }
}

/** null 인 값은 바꾸지 않는다. */
data class BookmarkFolderChange(val name: String?, val emoji: String?, val visibility: FolderVisibility?) {
    companion object {
        fun of(name: String?, emoji: String?, visibility: String?) = BookmarkFolderChange(
            name = name?.let(BookmarkFolders::name),
            emoji = emoji?.let(BookmarkFolders::emoji),
            visibility = visibility?.let(BookmarkFolders::visibility),
        )
    }
}

object BookmarkFolders {
    const val MAX_PER_USER = 50
    const val MAX_PLACES = 500
    const val MAX_NAME_LENGTH = 20
    const val DEFAULT_EMOJI = "📁"

    private const val MAX_EMOJI_CODE_POINTS = 16
    private const val KEYCAP = 0x20E3
    private val REGIONAL_INDICATORS = 0x1F1E6..0x1F1FF
    private val ONE_GRAPHEME = Regex("\\X")

    /** 앞뒤 공백을 지운 1~20자. 길이는 DB varchar 처럼 코드 포인트로 센다. */
    fun name(raw: String): String {
        val name = raw.trim()
        if (name.isEmpty() || name.codePointCount(0, name.length) > MAX_NAME_LENGTH) {
            throw InvalidFolderException("폴더 이름은 1~${MAX_NAME_LENGTH}자여야 합니다.")
        }
        return name
    }

    /** 그림 문자 하나. 비면 [DEFAULT_EMOJI]. */
    fun emoji(raw: String): String {
        if (raw.isEmpty()) return DEFAULT_EMOJI
        val codePoints = raw.codePoints().toArray()
        val pictograph = codePoints.any {
            Character.isExtendedPictographic(it) || it in REGIONAL_INDICATORS || it == KEYCAP
        }
        if (codePoints.size > MAX_EMOJI_CODE_POINTS || !pictograph || !ONE_GRAPHEME.matches(raw)) {
            throw InvalidFolderException("emoji는 그림 문자 하나여야 합니다.")
        }
        return raw
    }

    fun visibility(raw: String): FolderVisibility =
        FolderVisibility.entries.find { it.name == raw }
            ?: throw InvalidFolderException("visibility는 PRIVATE 또는 PUBLIC이어야 합니다.")

    fun checkCanCreate(folderCount: Int) {
        if (folderCount >= MAX_PER_USER) throw FolderLimitException()
    }

    /** 이미 넣은 가게는 몇 곳이든 된다 (멱등). */
    fun checkCanAddPlace(alreadyIn: Boolean, placeCount: Int) {
        if (!alreadyIn && placeCount >= MAX_PLACES) throw FolderPlaceLimitException()
    }
}
