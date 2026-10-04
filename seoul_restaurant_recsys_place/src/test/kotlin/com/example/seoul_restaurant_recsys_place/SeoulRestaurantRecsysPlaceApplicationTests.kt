package com.example.seoul_restaurant_recsys_place

import org.junit.jupiter.api.Test
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.testcontainers.service.connection.ServiceConnection
import org.testcontainers.junit.jupiter.Container
import org.testcontainers.junit.jupiter.Testcontainers
import org.testcontainers.postgresql.PostgreSQLContainer
import org.testcontainers.utility.DockerImageName

@SpringBootTest
@Testcontainers
class SeoulRestaurantRecsysPlaceApplicationTests {

    companion object {
        @Container
        @ServiceConnection
        @JvmStatic
        val postgis = PostgreSQLContainer(
            DockerImageName.parse("postgis/postgis:17-3.5").asCompatibleSubstituteFor("postgres")
        )
    }

    @Test
    fun contextLoads() {
    }
}
