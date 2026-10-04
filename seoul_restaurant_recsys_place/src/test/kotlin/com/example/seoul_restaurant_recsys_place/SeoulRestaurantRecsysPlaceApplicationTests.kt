package com.example.seoul_restaurant_recsys_place

import org.junit.jupiter.api.Test
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import

@SpringBootTest
@Import(TestcontainersConfig::class)
class SeoulRestaurantRecsysPlaceApplicationTests {

    @Test
    fun contextLoads() {
    }
}
