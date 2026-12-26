import Foundation
import Observation

/// 주소·역·가게 검색 결과 한 줄 (`GET /api/v1/places/search`).
public struct SearchItem: Equatable, Sendable, Decodable, Identifiable {
    /// 결과 종류. 모르는 값은 실패가 아니라 `.unknown` (서버에 종류가 늘어도 깨지지 않는다).
    public enum Kind: Equatable, Sendable, Decodable {
        case station, area, address, place
        case unknown(String)

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            switch raw {
            case "STATION": self = .station
            case "AREA": self = .area
            case "ADDRESS": self = .address
            case "PLACE": self = .place
            default: self = .unknown(raw)
            }
        }

        /// 결과를 눌렀을 때 지도 줌: 지역·역은 넓게(15), 주소·가게는 가깝게(17).
        public var zoom: Double {
            switch self {
            case .address, .place: 17
            default: 15
            }
        }
    }

    public let type: Kind
    public let title: String
    public let subtitle: String?
    public let lat: Double
    public let lng: Double
    /// `PLACE`일 때만 (상세 화면에 쓴다)
    public let place: PlaceSummary?

    public init(type: Kind, title: String, subtitle: String?, lat: Double, lng: Double, place: PlaceSummary?) {
        self.type = type
        self.title = title
        self.subtitle = subtitle
        self.lat = lat
        self.lng = lng
        self.place = place
    }

    public var id: String { "\(type)-\(title)-\(lat)-\(lng)" }
    public var coordinate: Coordinate { Coordinate(lat: lat, lng: lng) }
}

public struct SearchResult: Equatable, Sendable, Decodable {
    public let items: [SearchItem]
}

/// 검색 화면 상태. 입력을 멈추고 300ms 뒤 검색하고, 새 입력이 오면 이전 요청을 취소한다.
@MainActor @Observable
public final class SearchModel {
    public enum State: Equatable, Sendable {
        case idle, loading, empty, failed
        case results([SearchItem])

        public var items: [SearchItem] {
            if case .results(let items) = self { return items }
            return []
        }

        /// 결과 없음·오류일 때 화면 문구
        public var message: String? {
            switch self {
            case .empty: "검색 결과가 없어요"
            case .failed: "검색하지 못했어요"
            default: nil
            }
        }
    }

    /// 서버와 같은 길이 규칙 (코드 포인트 2~50자). 벗어나면 부르지 않는다.
    public nonisolated static let lengthRange = 2...50

    public private(set) var state: State = .idle

    private let api: TastileAPI
    private let clock: Clock
    private let debounce: Duration
    private var task: Task<Void, Never>?
    private var lastText: String?

    /// 참이면 가게 결과만 남긴다 (일기 쓰기용 가게 찾기, front-list-first.md 3)
    private let placesOnly: Bool

    public init(api: TastileAPI, clock: Clock = SystemClock(), debounce: Duration = .milliseconds(300),
                placesOnly: Bool = false) {
        self.api = api
        self.placesOnly = placesOnly
        self.clock = clock
        self.debounce = debounce
    }

    /// 입력이 바뀔 때마다 부른다.
    public func update(query: String) {
        task?.cancel()
        guard let text = Self.normalize(query) else {
            lastText = nil
            state = .idle
            return
        }
        lastText = text
        task = Task { [clock, debounce] in
            do { try await clock.sleep(for: debounce) } catch { return }
            await self.search(text)
        }
    }

    /// 오류 뒤 "다시 시도": 디바운스 없이 마지막 검색어로 바로 부른다.
    public func retry() {
        guard let text = lastText else { return }
        task?.cancel()
        task = Task { await self.search(text) }
    }

    /// 앞뒤 공백 제거, 연속 공백은 하나로. 길이 규칙을 벗어나면 nil.
    nonisolated static func normalize(_ raw: String) -> String? {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return lengthRange.contains(text.unicodeScalars.count) ? text : nil
    }

    private func search(_ text: String) async {
        state = .loading
        do {
            let all = try await api.search(query: text)
            let items = placesOnly ? all.filter { $0.type == .place } : all
            guard !Task.isCancelled else { return }
            state = items.isEmpty ? .empty : .results(items)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}
