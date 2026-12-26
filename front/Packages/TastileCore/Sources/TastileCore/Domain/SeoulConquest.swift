/// 구·동마다 얼마나 다녔는지 (spec/features/front-trip-look.md 3절, front-conquest-dong.md 2절)
public enum ConquestLevel: Sendable, Equatable {
    case none, light, strong

    /// 0번 none, 1~2번 light, 3번 이상 strong
    static func of(_ visits: Int) -> ConquestLevel {
        switch visits {
        case ...0: .none
        case 1...2: .light
        default: .strong
        }
    }
}

/// 일기장 "나의 서울 정복" 판의 집계. 다녀온 가게 목록에서 만든다 (누적)
public struct ConquestBoard: Equatable, Sendable {
    /// 구 이름 → 그 구 가게들의 방문 수 합 (0번인 구는 없다)
    public let visits: [String: Int]
    private let dongVisitsByGu: [String: [String: Int]]
    private let placesByGu: [String: [VisitedPlace]]
    private let placesByDong: [String: [VisitedPlace]]

    /// 1번 이상 간 구 수
    public var conquered: Int { visits.count }

    public func level(_ gu: String) -> ConquestLevel { .of(visits[gu] ?? 0) }

    /// 그 구의 동 이름 → 방문 수 합 (0번인 동은 없다)
    public func dongVisits(in gu: String) -> [String: Int] { dongVisitsByGu[gu] ?? [:] }

    public func dongLevel(_ dong: String, in gu: String) -> ConquestLevel { .of(dongVisits(in: gu)[dong] ?? 0) }

    /// 그 구에서 1번 이상 간 동 수
    public func conqueredDongs(in gu: String) -> Int { dongVisits(in: gu).count }

    /// 그 구의 다녀온 가게. 최근 방문순, 같은 날이면 가게 id 큰 것 먼저
    public func places(in gu: String) -> [VisitedPlace] { placesByGu[gu] ?? [] }

    /// 그 동의 다녀온 가게. 정렬은 `places(in:)`과 같다
    public func places(inDong dong: String, gu: String) -> [VisitedPlace] { placesByDong[Self.key(gu, dong)] ?? [] }

    static func key(_ gu: String, _ dong: String) -> String { gu + " " + dong }

    init(visits: [String: Int], dongVisitsByGu: [String: [String: Int]],
         placesByGu: [String: [VisitedPlace]], placesByDong: [String: [VisitedPlace]]) {
        self.visits = visits
        self.dongVisitsByGu = dongVisitsByGu
        self.placesByGu = placesByGu
        self.placesByDong = placesByDong
    }
}

public enum SeoulConquest {
    /// 가게 좌표로 동을 찾고, 구는 그 동의 구로 센다. 어느 동에도 없으면 세지 않는다
    public static func board(_ visited: [VisitedPlace], dongs: SeoulDongs) -> ConquestBoard {
        var visits: [String: Int] = [:]
        var dongVisits: [String: [String: Int]] = [:]
        var byGu: [String: [VisitedPlace]] = [:]
        var byDong: [String: [VisitedPlace]] = [:]
        for item in visited {
            guard let dong = dongs.locate(lat: item.place.lat, lng: item.place.lng) else { continue }
            visits[dong.gu, default: 0] += item.visitCount
            dongVisits[dong.gu, default: [:]][dong.name, default: 0] += item.visitCount
            byGu[dong.gu, default: []].append(item)
            byDong[ConquestBoard.key(dong.gu, dong.name), default: []].append(item)
        }
        let newestFirst: (VisitedPlace, VisitedPlace) -> Bool = {
            ($0.latest.visitedOn, $0.place.id) > ($1.latest.visitedOn, $1.place.id)
        }
        return ConquestBoard(visits: visits, dongVisitsByGu: dongVisits,
                             placesByGu: byGu.mapValues { $0.sorted(by: newestFirst) },
                             placesByDong: byDong.mapValues { $0.sorted(by: newestFirst) })
    }
}
