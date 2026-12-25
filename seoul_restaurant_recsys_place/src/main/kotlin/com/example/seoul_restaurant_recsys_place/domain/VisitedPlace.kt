package com.example.seoul_restaurant_recsys_place.domain

import java.time.LocalDate

/** 다녀온 가게 하나 (spec/features/front-visit-diary.md). [visitCount]는 그 가게의 내 일기 수. */
data class VisitedPlace(val place: PlaceSummary, val visitCount: Int, val latest: LatestDiary) {
    companion object {
        /** 나눠 받지 않는다. 넘으면 최근 방문한 곳부터 이만큼만 준다. */
        const val MAX = 1000
    }
}

/** 그 가게의 가장 최근 일기 (간 날짜, 같으면 id가 큰 것). */
data class LatestDiary(
    val id: Long,
    val visitedOn: LocalDate,
    val rating: Int,
    val content: String?,
    val tags: List<ReviewTag>,
)
