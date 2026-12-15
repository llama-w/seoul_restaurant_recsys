package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.application.port.`in`.TileResult

data class TileResponse(val z: Int, val x: Int, val y: Int, val items: List<PlaceResponse>) {
    companion object {
        fun from(result: TileResult) =
            TileResponse(result.tile.z, result.tile.x, result.tile.y, result.places.map(PlaceResponse::from))
    }
}
