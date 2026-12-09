package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

class InvalidLimitException(message: String) : RuntimeException(message)

class UnknownCategoryException(code: String) : RuntimeException("존재하지 않는 category: $code")

data class SearchPlacesQuery(
    val bbox: BoundingBox,
    val category: String? = null,
    val limit: Int = DEFAULT_LIMIT,
) {
    init {
        if (limit !in 1..MAX_LIMIT) throw InvalidLimitException("limit은 1~$MAX_LIMIT 사이여야 합니다.")
    }

    companion object {
        const val DEFAULT_LIMIT = 50
        const val MAX_LIMIT = 200
    }
}

interface SearchPlacesUseCase {
    fun search(query: SearchPlacesQuery): List<PlaceSummary>
}
