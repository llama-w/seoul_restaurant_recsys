package com.example.seoul_restaurant_recsys_place.domain

/** 리뷰 선택 버튼 (spec/features/place-review-tags.md). 선언 순서가 화면의 버튼 순서다. 추천 점수와 리뷰 이벤트에는 쓰지 않는다. */
enum class ReviewTag {
    SOLO,
    GROUP,
    VALUE,
    WAITING,
    CLEAN,
}

data class ReviewTagCount(val tag: ReviewTag, val count: Int)

object ReviewTags {
    /** 코드 목록을 집합으로 바꾼다. 중복은 하나로 치고 모르는 코드는 [InvalidReviewException]. */
    fun parse(codes: List<String>): Set<ReviewTag> =
        codes.mapTo(LinkedHashSet()) { code ->
            ReviewTag.entries.firstOrNull { it.name == code } ?: throw InvalidReviewException("모르는 tags 코드입니다: $code")
        }

    /** 많은 순(같으면 버튼 순서), 0명은 뺀다. */
    fun rank(counts: Map<ReviewTag, Int>): List<ReviewTagCount> =
        counts.filterValues { it > 0 }
            .map { (tag, count) -> ReviewTagCount(tag, count) }
            .sortedWith(compareByDescending<ReviewTagCount> { it.count }.thenBy { it.tag.ordinal })
}
