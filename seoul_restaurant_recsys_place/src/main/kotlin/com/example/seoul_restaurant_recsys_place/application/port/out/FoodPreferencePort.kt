package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.FoodPreference
import com.example.seoul_restaurant_recsys_place.domain.MyBookmark
import com.example.seoul_restaurant_recsys_place.domain.MyReview

/** 추천에 쓰는 저장된 취향과 그 유저의 리뷰 수 (리뷰는 upTo 까지만 센다). */
data class StoredTaste(val preference: FoodPreference?, val reviewCount: Int)

/** 취향 + 거리 추천용: 저장된 취향과 그 유저의 리뷰·즐겨찾기 전부. */
data class TasteSignals(val preference: FoodPreference?, val reviews: List<MyReview>, val bookmarks: List<MyBookmark> = emptyList())

interface FoodPreferencePort {
    /** 저장한 적 없으면 null. */
    fun find(userId: Long): FoodPreference?

    /** 전체 교체 (없으면 만든다). */
    fun save(userId: Long, preference: FoodPreference)

    /** 추천 경로용: 취향과 리뷰 수를 한 번에 읽는다. 실패하면 사유를 로그로 남기고 예외를 그대로 던진다. */
    fun findWithReviewCount(userId: Long, reviewCountUpTo: Int): StoredTaste

    /** engine=taste 추천 경로용: 취향과 리뷰·즐겨찾기를 읽는다. 실패하면 사유를 로그로 남기고 예외를 그대로 던진다. */
    fun findTasteSignals(userId: Long): TasteSignals
}
