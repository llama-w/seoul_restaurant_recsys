package com.example.seoul_restaurant_recsys_place.config

import org.springframework.context.annotation.Configuration
import org.springframework.scheduling.annotation.EnableScheduling

/** 탈퇴 이벤트 폴링 (adapter/in/messaging). */
@Configuration
@EnableScheduling
class SchedulingConfig
