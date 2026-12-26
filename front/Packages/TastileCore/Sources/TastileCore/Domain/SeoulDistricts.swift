import Foundation

/// 추천을 부를 동네와 그 범위 (front-list-first.md 2-2). 앱을 다시 켜도 기억하려고 Codable이다.
public struct RecommendArea: Equatable, Sendable, Codable {
    public let title: String
    public let west: Double
    public let south: Double
    public let east: Double
    public let north: Double

    public init(title: String, west: Double, south: Double, east: Double, north: Double) {
        self.title = title
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }

    public var bounds: Bounds { Bounds(west: west, south: south, east: east, north: north) }
    public var chipLabel: String { "📍 \(title) ▾" }
}

/// 서울 25개 구의 범위. 2026-12-26 로컬 place DB에서 `서울`로 시작하는 영업 중 가게 좌표를
/// 구마다 모아 위도·경도 1%~99% 값으로 정했다.
public enum SeoulDistricts {
    public static let districts: [RecommendArea] = [
        RecommendArea(title: "강남구", west: 127.0203, south: 37.4729, east: 127.1042, north: 37.5281),
        RecommendArea(title: "강동구", west: 127.1215, south: 37.5240, east: 127.1743, north: 37.5677),
        RecommendArea(title: "강북구", west: 127.0061, south: 37.6116, east: 127.0435, north: 37.6631),
        RecommendArea(title: "강서구", west: 126.8030, south: 37.5284, east: 126.8743, north: 37.5773),
        RecommendArea(title: "관악구", west: 126.9027, south: 37.4653, east: 126.9811, north: 37.4912),
        RecommendArea(title: "광진구", west: 127.0632, south: 37.5307, east: 127.1075, north: 37.5699),
        RecommendArea(title: "구로구", west: 126.8213, south: 37.4799, east: 126.9011, north: 37.5105),
        RecommendArea(title: "금천구", west: 126.8770, south: 37.4402, east: 126.9126, north: 37.4845),
        RecommendArea(title: "노원구", west: 127.0525, south: 37.6156, east: 127.0894, north: 37.6802),
        RecommendArea(title: "도봉구", west: 127.0135, south: 37.6339, east: 127.0514, north: 37.6884),
        RecommendArea(title: "동대문구", west: 127.0243, south: 37.5623, east: 127.0746, north: 37.6029),
        RecommendArea(title: "동작구", west: 126.9077, south: 37.4773, east: 126.9817, north: 37.5148),
        RecommendArea(title: "마포구", west: 126.8885, south: 37.5390, east: 126.9586, north: 37.5813),
        RecommendArea(title: "서대문구", west: 126.9077, south: 37.5561, east: 126.9673, north: 37.5990),
        RecommendArea(title: "서초구", west: 126.9826, south: 37.4482, east: 127.0573, north: 37.5164),
        RecommendArea(title: "성동구", west: 127.0138, south: 37.5369, east: 127.0667, north: 37.5703),
        RecommendArea(title: "성북구", west: 126.9967, south: 37.5805, east: 127.0649, north: 37.6198),
        RecommendArea(title: "송파구", west: 127.0793, south: 37.4771, east: 127.1527, north: 37.5348),
        RecommendArea(title: "양천구", west: 126.8271, south: 37.5088, east: 126.8826, north: 37.5493),
        RecommendArea(title: "영등포구", west: 126.8848, south: 37.4892, east: 126.9379, north: 37.5385),
        RecommendArea(title: "용산구", west: 126.9549, south: 37.5199, east: 127.0092, north: 37.5543),
        RecommendArea(title: "은평구", west: 126.8950, south: 37.5815, east: 126.9396, north: 37.6544),
        RecommendArea(title: "종로구", west: 126.9581, south: 37.5687, east: 127.0217, north: 37.6070),
        RecommendArea(title: "중구", west: 126.9661, south: 37.5525, east: 127.0219, north: 37.5699),
        RecommendArea(title: "중랑구", west: 127.0733, south: 37.5732, east: 127.1074, north: 37.6170),
    ]

    /// 25개 구를 모두 감싼 사각형
    public static let all = RecommendArea(
        title: "서울 전체",
        west: districts.map(\.west).min()!, south: districts.map(\.south).min()!,
        east: districts.map(\.east).max()!, north: districts.map(\.north).max()!)

    public static func named(_ title: String) -> RecommendArea? {
        title == all.title ? all : districts.first { $0.title == title }
    }

    /// 검색으로 고른 곳 둘레 가로세로 약 2km
    public static let nearLatSpan = 0.009
    public static let nearLngSpan = 0.0113

    public static func near(title: String, center: Coordinate) -> RecommendArea {
        RecommendArea(title: "\(title) 근처",
                      west: center.lng - nearLngSpan, south: center.lat - nearLatSpan,
                      east: center.lng + nearLngSpan, north: center.lat + nearLatSpan)
    }
}
