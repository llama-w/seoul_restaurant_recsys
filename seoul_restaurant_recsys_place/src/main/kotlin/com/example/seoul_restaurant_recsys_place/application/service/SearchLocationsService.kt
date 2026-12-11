package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchLocationsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.LocationSearchPort
import com.example.seoul_restaurant_recsys_place.domain.LocationQuery
import com.example.seoul_restaurant_recsys_place.domain.LocationResult
import com.example.seoul_restaurant_recsys_place.domain.MAX_LOCATION_RESULTS
import com.example.seoul_restaurant_recsys_place.domain.addressResults
import com.example.seoul_restaurant_recsys_place.domain.areaResults
import com.example.seoul_restaurant_recsys_place.domain.mergeLocationResults
import com.example.seoul_restaurant_recsys_place.domain.placeResults
import com.example.seoul_restaurant_recsys_place.domain.stationResult

class SearchLocationsService(
    private val port: LocationSearchPort,
) : SearchLocationsUseCase {

    override fun search(query: LocationQuery): List<LocationResult> {
        val text = query.text
        val station = if (query.isStation) stationResult(text, port.findStationCluster(text)) else null
        val areas = areaResults(port.findAreaGroups(text))
        val addresses = if (query.isAddress) addressResults(port.findAddressGroups(text)) else emptyList()
        val places = placeResults(port.findPlacesByName(text, MAX_LOCATION_RESULTS))
        return mergeLocationResults(station, areas, addresses, places)
    }
}
