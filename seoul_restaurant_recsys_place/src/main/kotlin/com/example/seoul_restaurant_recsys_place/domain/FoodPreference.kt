package com.example.seoul_restaurant_recsys_place.domain

class InvalidPreferenceException(message: String) : RuntimeException(message)

/** 최애·싫은 음식 (앱용 코드). 만들 때 규칙을 검사한다. */
data class FoodPreference(val likes: List<String>, val dislikes: List<String>) {
    companion object {
        const val MAX_PER_SIDE = 3

        fun of(likes: List<String>, dislikes: List<String>): FoodPreference {
            validateSide("좋아하는", likes)
            validateSide("싫어하는", dislikes)
            if (likes.any { it in dislikes }) {
                throw InvalidPreferenceException("같은 음식을 좋아하는 음식과 싫어하는 음식에 함께 고를 수 없습니다.")
            }
            return FoodPreference(likes, dislikes)
        }

        private fun validateSide(label: String, codes: List<String>) {
            if (codes.size > MAX_PER_SIDE) throw InvalidPreferenceException("$label 음식은 ${MAX_PER_SIDE}개까지 고를 수 있습니다.")
            if (codes.toSet().size != codes.size) throw InvalidPreferenceException("$label 음식에 같은 음식이 두 번 있습니다.")
            codes.firstOrNull { FoodCatalog.find(it) == null }?.let {
                throw InvalidPreferenceException("모르는 음식 코드입니다: $it")
            }
        }
    }
}
