package com.example.seoul_restaurant_recsys_place

import org.springframework.boot.test.context.TestConfiguration
import org.springframework.boot.testcontainers.service.connection.ServiceConnection
import org.springframework.context.annotation.Bean
import org.testcontainers.containers.GenericContainer
import org.testcontainers.kafka.KafkaContainer
import org.testcontainers.postgresql.PostgreSQLContainer
import org.testcontainers.utility.DockerImageName

/** 모든 통합 테스트가 하나의 PostGIS·Kafka·Redis 컨테이너를 공유한다 (같은 컨텍스트 캐시 사용). */
@TestConfiguration(proxyBeanMethods = false)
class TestcontainersConfig {

    @Bean
    @ServiceConnection
    fun postgis(): PostgreSQLContainer =
        PostgreSQLContainer(DockerImageName.parse("postgis/postgis:17-3.5").asCompatibleSubstituteFor("postgres"))

    // compose와 같은 브로커 이미지. 리뷰 발행 어댑터와 토픽 생성(NewTopic)이 여기에 붙는다.
    // Kafka 3.9는 CONTROLLER 리스너의 advertised 주소도 KAFKA_LISTENERS에서 가져와 0.0.0.0을 거부한다.
    // Testcontainers 기본값(CONTROLLER://0.0.0.0:9094)을 호스트 생략형으로 바꾼다 (compose와 같은 방식)
    @Bean
    @ServiceConnection
    fun kafka(): KafkaContainer =
        KafkaContainer(DockerImageName.parse("apache/kafka:3.9.0"))
            .withEnv("KAFKA_LISTENERS", "PLAINTEXT://0.0.0.0:9092,BROKER://0.0.0.0:9093,CONTROLLER://:9094")

    // 타일 캐시. 개발용 Redis(localhost:6379)에 테스트가 쓰지 않도록 모든 컨텍스트가 이 컨테이너를 쓴다
    @Bean
    @ServiceConnection(name = "redis")
    fun redis(): GenericContainer<*> = GenericContainer(DockerImageName.parse("redis:7-alpine")).withExposedPorts(6379)
}
