package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.application.port.`in`.PreferenceView

data class PreferenceResponse(val onboarded: Boolean, val likes: List<String>, val dislikes: List<String>) {
    companion object {
        fun from(view: PreferenceView) = PreferenceResponse(view.onboarded, view.likes, view.dislikes)
    }
}
