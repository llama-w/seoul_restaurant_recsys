import Foundation

/// 가게 상세의 메뉴 카드 (place-menus.md). 가격은 오래된 자료라 읽지 않는다.
public struct PlaceMenus: Equatable, Sendable {
    public static let none = PlaceMenus(names: [], source: nil, asOf: nil)
    private static let previewCount = 10

    public let names: [String]
    let source: String?
    let asOf: String?

    public init(names: [String], source: String?, asOf: String?) {
        self.names = names
        self.source = source
        self.asOf = asOf
    }

    public var isEmpty: Bool { names.isEmpty }

    /// 처음에는 10개, 펼치면 전부
    public func visible(expanded: Bool) -> [String] {
        expanded ? names : Array(names.prefix(Self.previewCount))
    }

    /// 더 있을 때만 `메뉴 11개 모두 보기`
    public func moreLabel(expanded: Bool) -> String? {
        expanded || names.count <= Self.previewCount ? nil : "메뉴 \(names.count)개 모두 보기"
    }

    /// `2022년 자료라 지금과 다를 수 있어요 · 서울관광재단`
    public var footnote: String {
        [asOf.map { "\($0)년 자료라 지금과 다를 수 있어요" }, source].compactMap { $0 }.joined(separator: " · ")
    }

    /// 불러오지 못하면 없음 (카드를 그리지 않는다)
    public static func load(api: TastileAPI, placeId: Int) async -> PlaceMenus {
        (try? await api.menus(placeId: placeId)) ?? .none
    }
}

/// `GET /places/{id}`에서 앱이 쓰는 부분. 가게 정보는 목록에서 넘긴 값을 쓴다
struct PlaceDetail: Decodable {
    let menus: PlaceMenus

    private struct Menus: Decodable {
        struct Item: Decodable { let name: String }
        let items: [Item]
        let source: String?
        let asOf: String?
    }

    private enum CodingKeys: String, CodingKey { case menus }

    init(from decoder: Decoder) throws {
        let m = try decoder.container(keyedBy: CodingKeys.self).decode(Menus.self, forKey: .menus)
        menus = PlaceMenus(names: m.items.map(\.name), source: m.source, asOf: m.asOf)
    }
}
