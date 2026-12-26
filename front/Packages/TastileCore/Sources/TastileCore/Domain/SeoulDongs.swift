import Foundation

/// 한 행정동의 경계 (외곽선 여러 개일 수 있다)
public struct DongShape: Sendable, Equatable {
    public let gu: String
    public let name: String
    public let rings: [[Coordinate]]

    public init(gu: String, name: String, rings: [[Coordinate]]) {
        self.gu = gu
        self.name = name
        self.rings = rings
    }
}

/// 서울 행정동 경계 (vuski/admdongkor ver20261001, CC BY 4.0, 원자료 통계청 SGIS).
/// `front/scripts/seoul-dongs.py`가 만든 번들 JSON을 읽는다 (front-conquest-dong.md 1·2절)
public struct SeoulDongs: Sendable {
    public let shapes: [DongShape]
    private let boxes: [Box]

    private struct Box: Sendable { let minLat, maxLat, minLng, maxLng: Double }
    private struct Raw: Decodable { let gu: String; let name: String; let rings: [[[Double]]] }

    public init(_ shapes: [DongShape]) {
        self.shapes = shapes
        boxes = shapes.map { shape in
            let all = shape.rings.flatMap { $0 }
            return Box(minLat: all.map(\.lat).min() ?? 0, maxLat: all.map(\.lat).max() ?? 0,
                       minLng: all.map(\.lng).min() ?? 0, maxLng: all.map(\.lng).max() ?? 0)
        }
    }

    /// 번들 JSON을 읽는다. 읽지 못하면 동이 없다
    public static func load() -> SeoulDongs {
        guard let url = Bundle.module.url(forResource: "seoul-dongs", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raws = try? JSONDecoder().decode([Raw].self, from: data) else { return SeoulDongs([]) }
        return SeoulDongs(raws.map { raw in
            DongShape(gu: raw.gu, name: raw.name, rings: raw.rings.map { ring in
                ring.compactMap { $0.count == 2 ? Coordinate(lat: $0[1], lng: $0[0]) : nil }
            })
        })
    }

    /// 좌표가 들어 있는 동. 경계 상자로 거른 뒤 고리마다 점-다각형 판정. 어느 동에도 없으면 nil
    public func locate(lat: Double, lng: Double) -> DongShape? {
        for (i, shape) in shapes.enumerated() {
            let b = boxes[i]
            guard lat >= b.minLat, lat <= b.maxLat, lng >= b.minLng, lng <= b.maxLng else { continue }
            if shape.rings.contains(where: { Self.contains($0, lat: lat, lng: lng) }) { return shape }
        }
        return nil
    }

    /// 그 구의 동 (이름순)
    public func dongs(in gu: String) -> [DongShape] { shapes.filter { $0.gu == gu } }

    /// ray casting
    static func contains(_ ring: [Coordinate], lat: Double, lng: Double) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.lat > lat) != (b.lat > lat),
               lng < (b.lng - a.lng) * (lat - a.lat) / (b.lat - a.lat) + a.lng {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}

/// 위경도를 틀 좌표로: 등장방형 투영, 비율 유지, 가운데 맞춤, 북쪽이 위
public struct GeoFrame: Sendable {
    private let minLng, maxLat, k, scale, offsetX, offsetY: Double

    /// 고리들의 경계 상자를 틀에 맞춘다. 점이 없거나 폭·높이가 0이면 nil
    public init?(rings: [[Coordinate]], width: Double, height: Double) {
        let all = rings.flatMap { $0 }
        guard let minLng = all.map(\.lng).min(), let maxLng = all.map(\.lng).max(),
              let minLat = all.map(\.lat).min(), let maxLat = all.map(\.lat).max() else { return nil }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let spanX = (maxLng - minLng) * k, spanY = maxLat - minLat
        guard spanX > 0, spanY > 0 else { return nil }
        let scale = min(width / spanX, height / spanY)
        self.minLng = minLng
        self.maxLat = maxLat
        self.k = k
        self.scale = scale
        offsetX = (width - spanX * scale) / 2
        offsetY = (height - spanY * scale) / 2
    }

    public func point(_ c: Coordinate) -> (x: Double, y: Double) {
        (x: offsetX + (c.lng - minLng) * k * scale, y: offsetY + (maxLat - c.lat) * scale)
    }
}
