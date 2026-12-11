package com.example.seoul_restaurant_recsys_place.application.port.`in`

data class PreferenceView(val onboarded: Boolean, val likes: List<String>, val dislikes: List<String>)

interface FoodPreferenceUseCase {
    fun get(userId: Long): PreferenceView

    /** 전체 교체하고 온보딩을 마친 것으로 본다. 규칙 위반은 InvalidPreferenceException 이고 저장하지 않는다. */
    fun replace(userId: Long, likes: List<String>, dislikes: List<String>): PreferenceView
}
