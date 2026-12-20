package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.domain.MyReviewItem

class MyReviewService(
    private val myReviewPort: MyReviewPort,
) : MyReviewsUseCase {

    override fun list(userId: Long): List<MyReviewItem> = myReviewPort.findMine(userId, MyReviewItem.MAX_LIST)
}
