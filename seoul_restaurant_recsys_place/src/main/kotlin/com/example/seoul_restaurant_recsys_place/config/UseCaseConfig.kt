package com.example.seoul_restaurant_recsys_place.config

import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.service.SearchPlacesService
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration

/** application 계층은 프레임워크를 모르므로 빈 조립은 config에서 한다. */
@Configuration
class UseCaseConfig {

    @Bean
    fun searchPlacesUseCase(placeQueryPort: PlaceQueryPort): SearchPlacesUseCase =
        SearchPlacesService(placeQueryPort)
}
