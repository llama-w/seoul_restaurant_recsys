package com.example.seoul_restaurant_recsys_place.config

import com.example.seoul_restaurant_recsys_place.adapter.out.messaging.ReviewKafkaPublisher
import org.apache.kafka.clients.admin.NewTopic
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.kafka.config.TopicBuilder

/** place가 발행하는 토픽은 place가 기동 시 만든다 (토픽 소유자 = 발행자, 브로커 자동 생성은 꺼져 있다). */
@Configuration
class KafkaTopicConfig {

    @Bean
    fun reviewCreatedTopic(): NewTopic =
        TopicBuilder.name(ReviewKafkaPublisher.TOPIC).partitions(3).replicas(1).build()
}
