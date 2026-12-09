package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import org.springframework.data.jpa.repository.JpaRepository

interface ReviewJpaRepository : JpaRepository<ReviewEntity, Long>
