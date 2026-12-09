package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.domain.TileCacheResult

data class TileResult(val tile: Tile, val places: List<PlaceSummary>, val cache: TileCacheResult)

interface GetTileUseCase {
    fun get(tile: Tile): TileResult
}
