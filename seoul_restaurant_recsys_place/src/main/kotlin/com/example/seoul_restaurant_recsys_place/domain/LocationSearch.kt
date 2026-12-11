package com.example.seoul_restaurant_recsys_place.domain

// 주소·역·가게 검색 (spec/features/place-location-search.md). 찾기는 DB가, 종류 판단·순서·개수는 여기서 정한다.

class InvalidLocationQueryException(message: String) : RuntimeException(message)

/** 정규화된 검색어: 앞뒤 공백 제거, 연속 공백은 하나로, 2~50자 (이모지 등은 코드 포인트 하나를 한 글자로 센다). */
class LocationQuery private constructor(val text: String) {

    /** `역`으로 끝나면 역(STATION) 후보로 찾는다. */
    val isStation: Boolean get() = text.endsWith("역")

    /** 숫자가 있으면 번지까지 쓴 주소(ADDRESS)로도 찾는다. */
    val isAddress: Boolean get() = text.any { it in '0'..'9' }

    override fun equals(other: Any?) = other is LocationQuery && other.text == text

    override fun hashCode() = text.hashCode()

    override fun toString() = "LocationQuery(${text.length} chars)" // 검색어를 로그에 남기지 않는다

    companion object {
        const val MIN_LENGTH = 2
        const val MAX_LENGTH = 50
        private val SPACES = Regex("\\s+")

        fun parse(raw: String?): LocationQuery {
            val text = raw?.trim()?.replace(SPACES, " ").orEmpty()
            if (text.codePointCount(0, text.length) !in MIN_LENGTH..MAX_LENGTH) {
                throw InvalidLocationQueryException("q는 ${MIN_LENGTH}~${MAX_LENGTH}자여야 합니다.")
            }
            return LocationQuery(text)
        }
    }
}

enum class LocationType { STATION, AREA, ADDRESS, PLACE }

/** 검색 결과 한 줄. [place]는 PLACE일 때만 있다. */
data class LocationResult(
    val type: LocationType,
    val title: String,
    val subtitle: String?,
    val lat: Double,
    val lng: Double,
    val place: PlaceSummary? = null,
)

/** 이름에 검색어가 든 가게 수와 그 좌표의 중앙값. */
data class PlaceCluster(val count: Int, val lat: Double, val lng: Double)

enum class AreaKind { GU, DONG, ROAD }

/** `구`, `구 동`(지번), `구 도로명`(도로명) 단위로 묶은 가게 수와 좌표 중앙값. */
data class AreaGroup(val kind: AreaKind, val title: String, val count: Int, val lat: Double, val lng: Double)

/** 같은 주소(도로명 또는 지번)의 가게 수와 좌표 중앙값. */
data class AddressGroup(val address: String, val count: Int, val lat: Double, val lng: Double)

const val STATION_MIN_PLACES = 5
const val MAX_AREA_RESULTS = 4
const val MAX_ADDRESS_RESULTS = 4
const val MAX_LOCATION_RESULTS = 10
const val STATION_SUBTITLE = "근처"

/** 이름에 역 이름이 든 가게가 [STATION_MIN_PLACES]곳 이상일 때만 역으로 본다. */
fun stationResult(stationName: String, cluster: PlaceCluster): LocationResult? =
    if (cluster.count < STATION_MIN_PLACES) {
        null
    } else {
        LocationResult(LocationType.STATION, stationName, STATION_SUBTITLE, cluster.lat, cluster.lng)
    }

/** 구 이름과 같으면 그 구 1개, 아니면 동·도로명 묶음을 가게 많은 순(같으면 이름순) 최대 [MAX_AREA_RESULTS]개. */
fun areaResults(groups: List<AreaGroup>): List<LocationResult> {
    val gu = groups.firstOrNull { it.kind == AreaKind.GU }
    val picked = if (gu != null) {
        listOf(gu)
    } else {
        groups.sortedWith(compareByDescending<AreaGroup> { it.count }.thenBy { it.title }).take(MAX_AREA_RESULTS)
    }
    return picked.map { LocationResult(LocationType.AREA, it.title, null, it.lat, it.lng) }
}

/** 같은 주소는 이미 하나로 묶여 온다. 가게 많은 순(같으면 주소순) 최대 [MAX_ADDRESS_RESULTS]개. */
fun addressResults(groups: List<AddressGroup>): List<LocationResult> =
    groups.sortedWith(compareByDescending<AddressGroup> { it.count }.thenBy { it.address })
        .take(MAX_ADDRESS_RESULTS)
        .map { LocationResult(LocationType.ADDRESS, it.address, null, it.lat, it.lng) }

/** 가게 순서는 찾을 때 정해져 온다 (이름 같음 → 시작함 → 포함, 리뷰 많은 순, id 순). */
fun placeResults(places: List<PlaceSummary>): List<LocationResult> =
    places.map { LocationResult(LocationType.PLACE, it.name, it.roadAddress, it.lat, it.lng, it) }

/** 역 → 지역 → 주소 → 가게 순으로 이어 붙여 최대 [MAX_LOCATION_RESULTS]개. */
fun mergeLocationResults(
    station: LocationResult?,
    areas: List<LocationResult>,
    addresses: List<LocationResult>,
    places: List<LocationResult>,
): List<LocationResult> = (listOfNotNull(station) + areas + addresses + places).take(MAX_LOCATION_RESULTS)
