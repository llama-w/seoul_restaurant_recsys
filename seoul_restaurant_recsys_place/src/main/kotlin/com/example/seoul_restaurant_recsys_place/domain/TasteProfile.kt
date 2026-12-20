package com.example.seoul_restaurant_recsys_place.domain

/**
 * 먹 등급과 스타일 칭호 (spec/features/front-meok-levels-hero.md).
 * 앱 Core 의 `TasteLevel`, `TasteTitle`과 같은 규칙이다. 한쪽을 바꾸면 다른 쪽도 바꾼다.
 */

/** 먹 등급: 리뷰 수(가게당 하나)로 정한다. 값은 화면의 `Lv.N`. */
object TasteLevel {
    private val MIN_REVIEWS = listOf(0, 1, 3, 10, 30)

    fun of(reviewCount: Int): Int = MIN_REVIEWS.count { reviewCount >= it }.coerceAtLeast(1)
}

/** 스타일 칭호. 코드는 태그 칭호는 태그 코드, 업종 칭호(러버)는 업종 코드. */
object TasteTitles {
    private const val MIN_REVIEWS = 5
    private const val MAX_SHOWN = 2

    /** 표 순서 (비율이 같으면 이 순서). */
    private val TAGS = listOf(ReviewTag.SOLO, ReviewTag.GROUP, ReviewTag.VALUE, ReviewTag.WAITING)

    /** 지도 업종 줄의 순서. */
    private val CATEGORIES = listOf(
        "KOREAN", "CHINESE", "JAPANESE", "WESTERN", "SNACK", "CHICKEN",
        "FASTFOOD", "CAFE", "PUB", "ASIAN", "ETC",
    )

    /** 화면에 보이는 칭호: 비율이 높은 것 먼저, 업종 칭호는 마지막, 2개까지. */
    fun of(reviews: List<MyReviewItem>): List<String> {
        if (reviews.size < MIN_REVIEWS) return emptyList()
        fun isHalf(count: Int) = count * 2 >= reviews.size
        // sortedByDescending 은 안정 정렬이라 비율이 같으면 표 순서가 남는다
        val tagTitles = TAGS.map { tag -> tag to reviews.count { tag in it.tags } }
            .filter { isHalf(it.second) }
            .sortedByDescending { it.second }
            .map { it.first.name }
        val counts = reviews.groupingBy { it.place.category }.eachCount()
        // maxByOrNull 은 첫 최댓값을 고르므로 동률이면 지도 업종 줄의 앞
        val category = CATEGORIES.filter { isHalf(counts[it] ?: 0) }.maxByOrNull { counts.getValue(it) }
        return (tagTitles + listOfNotNull(category)).take(MAX_SHOWN)
    }
}
