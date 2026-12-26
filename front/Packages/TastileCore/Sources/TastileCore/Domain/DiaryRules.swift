import Foundation

/// 일기장 달 머리글 하나와 그 달의 일기 (입력 순서 그대로)
public struct DiarySection: Equatable, Sendable, Identifiable {
    public let title: String
    public let items: [MyReviewItem]
    public var id: String { title }
}

/// 일기장 지도 점 색 (front-visit-diary.md 2-2). 화면이 `DesignTokens` 색으로 바꾼다
public enum DotTone: Equatable, Sendable { case primary, amber, muted }

/// 일기장 지도의 처음 카메라
public enum DiaryCamera: Equatable, Sendable {
    case cityHall
    case center(Coordinate, zoom: Double)
    case fit(Bounds)
}

/// 일기장 순수 규칙: 날짜는 모두 서울 날짜로 다룬다
public enum DiaryRules {
    public static let singleZoom: Double = 15
    public static let firstDay = "2000-01-01"

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }()

    private static func formatter(_ pattern: String, korean: Bool = false) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: korean ? "ko_KR" : "en_US_POSIX")
        f.dateFormat = pattern
        return f
    }

    /// `YYYY-MM-DD` (서울)
    public static func dayString(_ date: Date) -> String { formatter("yyyy-MM-dd").string(from: date) }

    /// `YYYY-MM-DD` → 그날 서울 0시
    public static func day(from text: String) -> Date? { formatter("yyyy-MM-dd").date(from: text) }

    /// `2026-12-25` → `12.25 (목)`. 형식이 틀리면 빈 문자열
    public static func dateText(_ visitedOn: String) -> String {
        guard let date = day(from: visitedOn) else { return "" }
        return formatter("MM.dd (E)", korean: true).string(from: date)
    }

    /// 간 날짜 순서를 지킨 채 달마다 묶는다 (`2026년 12월`)
    public static func monthSections(_ items: [MyReviewItem]) -> [DiarySection] {
        var sections: [DiarySection] = []
        for item in items {
            let title = monthTitle(item.visitedOn ?? String(item.createdAt.prefix(10)))
            if let last = sections.last, last.title == title {
                sections[sections.count - 1] = DiarySection(title: title, items: last.items + [item])
            } else {
                sections.append(DiarySection(title: title, items: [item]))
            }
        }
        return sections
    }

    private static func monthTitle(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count >= 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return "" }
        return "\(year)년 \(month)월"
    }

    /// 4~5 primary, 3 amber, 1~2 muted
    public static func dotTone(rating: Int) -> DotTone {
        switch rating {
        case 4...: .primary
        case 3: .amber
        default: .muted
        }
    }

    /// 0곳 서울시청, 1곳 그 가게 줌 15, 2곳 이상 모두 담는 범위
    public static func camera(for places: [VisitedPlace]) -> DiaryCamera {
        guard let first = places.first else { return .cityHall }
        if places.count == 1 { return .center(Coordinate(lat: first.place.lat, lng: first.place.lng), zoom: singleZoom) }
        let lats = places.map(\.place.lat)
        let lngs = places.map(\.place.lng)
        return .fit(Bounds(west: lngs.min()!, south: lats.min()!, east: lngs.max()!, north: lats.max()!))
    }
}
