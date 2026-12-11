package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.FoodPreferenceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PreferenceView
import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.domain.FoodPreference

class FoodPreferenceService(
    private val foodPreferencePort: FoodPreferencePort,
) : FoodPreferenceUseCase {

    override fun get(userId: Long): PreferenceView =
        foodPreferencePort.find(userId)?.let { view(it) } ?: PreferenceView(false, emptyList(), emptyList())

    override fun replace(userId: Long, likes: List<String>, dislikes: List<String>): PreferenceView {
        val preference = FoodPreference.of(likes, dislikes)
        foodPreferencePort.save(userId, preference)
        return view(preference)
    }

    private fun view(preference: FoodPreference) = PreferenceView(true, preference.likes, preference.dislikes)
}
