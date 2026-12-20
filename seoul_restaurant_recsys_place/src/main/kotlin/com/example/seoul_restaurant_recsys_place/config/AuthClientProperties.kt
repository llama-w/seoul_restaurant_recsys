package com.example.seoul_restaurant_recsys_place.config

import org.springframework.boot.context.properties.ConfigurationProperties
import java.time.Duration

/** auth 내부 API 설정 (`place.auth.*`). 호출에 재시도는 없다. */
@ConfigurationProperties(prefix = "place.auth")
data class AuthClientProperties(
    val baseUrl: String = "http://localhost:8000",
    val connectTimeout: Duration = Duration.ofMillis(100),
    val readTimeout: Duration = Duration.ofMillis(300),
)
