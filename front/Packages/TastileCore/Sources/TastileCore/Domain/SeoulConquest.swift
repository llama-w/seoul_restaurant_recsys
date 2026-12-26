/// 구마다 얼마나 다녔는지 (spec/features/front-trip-look.md 3-2)
public enum ConquestLevel: Sendable, Equatable {
    case none, light, strong
}

/// 일기장 "나의 서울 정복" 판의 집계. 다녀온 가게 목록에서 만든다 (누적)
public struct ConquestBoard: Equatable, Sendable {
    /// 구 이름 → 그 구 가게들의 방문 수 합 (0번인 구는 없다)
    public let visits: [String: Int]
    private let placesByDistrict: [String: [VisitedPlace]]

    init(visits: [String: Int], placesByDistrict: [String: [VisitedPlace]]) {
        self.visits = visits
        self.placesByDistrict = placesByDistrict
    }

    /// 1번 이상 간 구 수
    public var conquered: Int { visits.count }

    /// 0번 none, 1~2번 light, 3번 이상 strong
    public func level(_ district: String) -> ConquestLevel {
        switch visits[district] ?? 0 {
        case 0: .none
        case 1...2: .light
        default: .strong
        }
    }

    /// 그 구의 다녀온 가게. 최근 방문순, 같은 날이면 가게 id 큰 것 먼저
    public func places(in district: String) -> [VisitedPlace] { placesByDistrict[district] ?? [] }
}

public enum SeoulConquest {
    private static let names = Set(SeoulDistricts.districts.map(\.title))

    /// 도로명 주소의 구. 첫 낱말이 `서울`로 시작하고, 뒤 낱말 중 서울 구 이름과 같은 첫 낱말. 없으면 nil
    public static func district(of roadAddress: String?) -> String? {
        guard let words = roadAddress?.split(separator: " ").map(String.init),
              let first = words.first, first.hasPrefix("서울") else { return nil }
        return words.dropFirst().first { names.contains($0) }
    }

    public static func board(_ visited: [VisitedPlace]) -> ConquestBoard {
        var visits: [String: Int] = [:]
        var places: [String: [VisitedPlace]] = [:]
        for item in visited {
            guard let district = district(of: item.place.roadAddress) else { continue }
            visits[district, default: 0] += item.visitCount
            places[district, default: []].append(item)
        }
        for key in places.keys {
            places[key]?.sort { ($0.latest.visitedOn, $0.place.id) > ($1.latest.visitedOn, $1.place.id) }
        }
        return ConquestBoard(visits: visits, placesByDistrict: places)
    }
}
