package com.example.seoul_restaurant_recsys_place.adapter.`in`.web

import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetTileUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.TileResult
import com.example.seoul_restaurant_recsys_place.domain.InvalidTileException
import com.example.seoul_restaurant_recsys_place.domain.Tile
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController

data class TileResponse(val z: Int, val x: Int, val y: Int, val items: List<PlaceResponse>) {
    companion object {
        fun from(result: TileResult) =
            TileResponse(result.tile.z, result.tile.x, result.tile.y, result.places.map(PlaceResponse::from))
    }
}

/** 지도 타일(z/x/y) 안 영업 중 음식점, 인기순 상위 100. 캐시 결과는 `X-Cache: HIT|MISS|BYPASS` 헤더로 알린다. */
@RestController
@RequestMapping("/api/v1/places/tiles")
class TileController(
    private val getTile: GetTileUseCase,
) {

    // 경로 변수를 문자열로 받아 직접 파싱한다: 형식 오류도 PLACE_INVALID_TILE 로 응답하기 위해서
    @GetMapping("/{z}/{x}/{y}")
    fun tile(
        @PathVariable z: String,
        @PathVariable x: String,
        @PathVariable y: String,
    ): ResponseEntity<ApiResponse<TileResponse>> {
        val tile = Tile.of(parse(z), parse(x), parse(y))
        val result = getTile.get(tile)
        return ResponseEntity.ok()
            .header(X_CACHE, result.cache.name)
            .body(ApiResponse.ok(TileResponse.from(result)))
    }

    private fun parse(raw: String): Int =
        raw.toIntOrNull() ?: throw InvalidTileException("z, x, y는 정수여야 합니다.")

    companion object {
        const val X_CACHE = "X-Cache"
    }
}
