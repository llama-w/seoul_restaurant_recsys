package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.LatestDiary
import com.example.seoul_restaurant_recsys_place.domain.VisitedPlace

data class VisitedPlaceListResponse(val items: List<VisitedPlaceResponse>) {
    companion object {
        fun from(places: List<VisitedPlace>) = VisitedPlaceListResponse(places.map(VisitedPlaceResponse::from))
    }
}

/** 다녀온 가게 하나. place는 가게 요약, latest는 그 가게의 가장 최근 일기. */
data class VisitedPlaceResponse(
    val place: PlaceResponse,
    val visitCount: Int,
    val latest: LatestDiaryResponse,
) {
    companion object {
        fun from(visited: VisitedPlace) = VisitedPlaceResponse(
            place = PlaceResponse.from(visited.place),
            visitCount = visited.visitCount,
            latest = LatestDiaryResponse.from(visited.latest),
        )
    }
}

/** visitedOn은 "YYYY-MM-DD", tags는 버튼 코드. */
data class LatestDiaryResponse(
    val id: Long,
    val visitedOn: String,
    val rating: Int,
    val content: String?,
    val tags: List<String>,
) {
    companion object {
        fun from(diary: LatestDiary) = LatestDiaryResponse(
            id = diary.id,
            visitedOn = diary.visitedOn.toString(),
            rating = diary.rating,
            content = diary.content,
            tags = diary.tags.map { it.name },
        )
    }
}
