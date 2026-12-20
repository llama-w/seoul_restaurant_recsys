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
    private const val ZWJ = "\u200D"
    private const val VARIATION_SELECTOR = 0xFE0F
    private val SKIN_TONES = 0x1F3FB..0x1F3FF
    private val TAGS = 0xE0020..0xE007F
    private val REGIONAL_INDICATORS = 0x1F1E6..0x1F1FF
    private val KEYCAP_SEQUENCE = Regex("[0-9#*]\uFE0F?\u20E3")
    private val ONE_GRAPHEME = Regex("\\X")
    private val FORBIDDEN_TYPES = setOf(
        Character.CONTROL.toInt(),
        Character.LINE_SEPARATOR.toInt(),
        Character.PARAGRAPH_SEPARATOR.toInt(),
    )

    /** 앞뒤 공백을 지운 1~20자. 길이는 DB varchar 처럼 코드 포인트로 센다. */
    fun name(raw: String): String {
        // 끝의 줄바꿈이 trim 으로 사라지기 전에 본다
        if (raw.codePoints().anyMatch { Character.getType(it) in FORBIDDEN_TYPES }) {
            throw InvalidFolderException("폴더 이름에 줄바꿈이나 제어 문자는 쓸 수 없습니다.")
        }
        val name = raw.trim()
        if (name.codePoints().allMatch(::isInvisible) || name.codePointCount(0, name.length) > MAX_NAME_LENGTH) {
            throw InvalidFolderException("폴더 이름은 1~${MAX_NAME_LENGTH}자여야 합니다.")
        }
        return name
    }

    /** 공백류와 서식 문자(U+200B 등). */
    private fun isInvisible(codePoint: Int): Boolean =
        Character.isSpaceChar(codePoint) || Character.getType(codePoint) == Character.FORMAT.toInt()

    /** 그림 문자 하나. 비면 [DEFAULT_EMOJI]. */
    fun emoji(raw: String): String {
        if (raw.isEmpty()) return DEFAULT_EMOJI
        if (!isOneEmoji(raw)) throw InvalidFolderException("emoji는 그림 문자 하나여야 합니다.")
        return raw
    }

    private fun isOneEmoji(raw: String): Boolean {
        val codePoints = raw.codePoints().toArray()
        if (codePoints.size > MAX_EMOJI_CODE_POINTS || !ONE_GRAPHEME.matches(raw)) return false
        if (KEYCAP_SEQUENCE.matches(raw)) return true
        if (codePoints.all { it in REGIONAL_INDICATORS }) return codePoints.size == 2 // 국기
        return raw.split(ZWJ).all(::isPictograph)
    }

    /** 컬러 그림으로 보이는 문자 하나. ©처럼 글자 모양이 기본인 기호는 변형 선택자나 피부색이 있어야 한다. */
    private fun isPictograph(part: String): Boolean {
        val codePoints = part.codePoints().toArray()
        val base = codePoints.firstOrNull() ?: return false
        val modifiers = codePoints.drop(1)
        return Character.isExtendedPictographic(base) &&
            modifiers.all { it == VARIATION_SELECTOR || it in SKIN_TONES || it in TAGS } &&
            (Character.isEmojiPresentation(base) || modifiers.any { it == VARIATION_SELECTOR || it in SKIN_TONES })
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
