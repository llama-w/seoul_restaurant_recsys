package com.example.seoul_restaurant_recsys_place.config

import org.springframework.boot.context.properties.ConfigurationProperties
import java.time.Duration

/** recommend 호출 설정 (`place.recommend.*`). 재시도는 없다. */
@ConfigurationProperties(prefix = "place.recommend")
data class RecommendClientProperties(
    val baseUrl: String = "http://localhost:8001",
    val connectTimeout: Duration = Duration.ofMillis(100),
    val readTimeout: Duration = Duration.ofMillis(300),
    /** 개인화 정렬에 넘길 bbox 후보 상한 (인기순 상위에서 자른다). */
    val candidateLimit: Int = 5000,
)
