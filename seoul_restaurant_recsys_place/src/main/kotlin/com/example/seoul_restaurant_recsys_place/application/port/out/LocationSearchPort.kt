package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.AddressGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaGroup
import com.example.seoul_restaurant_recsys_place.domain.PlaceCluster
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

/** 영업 중 음식점의 이름·주소에서 검색어를 글자 그대로(`%`, `_`, `\` 포함) 찾는다. */
interface LocationSearchPort {
    /** 이름에 [text]가 든 가게 수와 좌표 중앙값. */
    fun findStationCluster(text: String): PlaceCluster

    /** 구 이름이 [text]와 같은 구, `구 동`·동(지번)이나 `구 도로명`·도로명(도로명 주소)이 [text]로 시작하는 묶음. */
    fun findAreaGroups(text: String): List<AreaGroup>

    /** 도로명·지번 주소에 [text]가 들어 있고 그 바로 뒤가 숫자가 아닌 주소 묶음 (가게 많은 순 최대 4개). */
    fun findAddressGroups(text: String): List<AddressGroup>

    /** 이름에 [text]가 든 가게를 이름 같음 → 시작함 → 포함, 리뷰 많은 순, id 순으로 최대 [limit]개. */
    fun findPlacesByName(text: String, limit: Int): List<PlaceSummary>
}
