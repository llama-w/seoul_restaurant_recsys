package com.example.seoul_restaurant_recsys_place.config

/**
 * 요청 ID 를 담는 MDC 키. 필터(adapter in)가 넣고 recommend 어댑터(adapter out)가 읽는다.
 * adapter 끼리 직접 참조하지 않도록 둘 다 이 상수를 쓴다.
 */
const val REQUEST_ID_MDC_KEY = "requestId"
