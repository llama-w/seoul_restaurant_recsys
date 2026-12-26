import Foundation

/// 한 구의 경계 (외곽선 여러 개일 수 있다)
public struct DistrictShape: Sendable {
    public let name: String
    public let rings: [[Coordinate]]
}

/// 서울 25개 구 경계 (통계청 2013, southkorea/seoul-maps, Apache 2.0). `front/scripts/seoul-boundaries.py`가 만든 번들 JSON을 읽는다
public enum SeoulBoundaries {
    private struct Raw: Decodable { let name: String; let rings: [[[Double]]] }

    /// 번들 JSON을 읽는다. 읽지 못하면 빈 배열
    public static func load() -> [DistrictShape] {
        guard let url = Bundle.module.url(forResource: "seoul-districts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raws = try? JSONDecoder().decode([Raw].self, from: data) else { return [] }
        return raws.map { raw in
            DistrictShape(name: raw.name, rings: raw.rings.map { ring in
                ring.compactMap { $0.count == 2 ? Coordinate(lat: $0[1], lng: $0[0]) : nil }
            })
        }
    }

    /// 등장방형 투영으로 틀 안에 비율을 지켜 가운데 맞춘다. 북쪽이 위다. 구 이름 → 외곽선마다 점들
    public static func project(_ shapes: [DistrictShape], width: Double, height: Double) -> [String: [[(x: Double, y: Double)]]] {
        let all = shapes.flatMap { $0.rings.flatMap { $0 } }
        guard let minLng = all.map(\.lng).min(), let maxLng = all.map(\.lng).max(),
              let minLat = all.map(\.lat).min(), let maxLat = all.map(\.lat).max() else { return [:] }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let spanX = (maxLng - minLng) * k, spanY = maxLat - minLat
        guard spanX > 0, spanY > 0 else { return [:] }
        let scale = min(width / spanX, height / spanY)
        let offsetX = (width - spanX * scale) / 2, offsetY = (height - spanY * scale) / 2
        var out: [String: [[(x: Double, y: Double)]]] = [:]
        for shape in shapes {
            out[shape.name] = shape.rings.map { ring in
                ring.map { c in (x: offsetX + (c.lng - minLng) * k * scale, y: offsetY + (maxLat - c.lat) * scale) }
            }
        }
        return out
    }
}
