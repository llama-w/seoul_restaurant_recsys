package com.example.seoul_restaurant_recsys_place

import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.testcontainers.service.connection.ServiceConnection
import org.springframework.context.annotation.Bean
import org.testcontainers.containers.GenericContainer
import org.testcontainers.postgresql.PostgreSQLContainer
import org.testcontainers.utility.DockerImageName

/** 모든 통합 테스트가 하나의 PostGIS·Redis 컨테이너를 공유한다 (같은 컨텍스트 캐시 사용). */
@TestConfiguration(proxyBeanMethods = false)
class TestcontainersConfig {

    @Bean
    @ServiceConnection
    fun postgis(): PostgreSQLContainer =
        PostgreSQLContainer(DockerImageName.parse("postgis/postgis:17-3.5").asCompatibleSubstituteFor("postgres"))

    // 타일 캐시·리뷰 이벤트 스트림. 개발용 Redis(localhost:6379)에 테스트가 쓰지 않도록 모든 컨텍스트가 이 컨테이너를 쓴다
    @Bean
    @ServiceConnection(name = "redis")
    fun redis(): GenericContainer<*> = GenericContainer(DockerImageName.parse("redis:7-alpine")).withExposedPorts(6379)
}
