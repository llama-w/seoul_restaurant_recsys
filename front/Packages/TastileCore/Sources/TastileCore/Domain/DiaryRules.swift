import Foundation

/// 일기장 달 머리글 하나와 그 달의 일기 (입력 순서 그대로)
public struct DiarySection: Equatable, Sendable, Identifiable {
    public let title: String
    public let items: [MyReviewItem]
    public var id: String { title }
}

/// 일기장 순수 규칙: 날짜는 모두 서울 날짜로 다룬다
public enum DiaryRules {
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
}
