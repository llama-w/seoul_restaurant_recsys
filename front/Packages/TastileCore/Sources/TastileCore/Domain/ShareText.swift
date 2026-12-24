import Foundation

/// 공유 시트에 보내는 글 (place-bookmark-folders.md "공유"). 받는 사람에게 앱이 없어도 된다.
public enum ShareText {
    private static let signature = "Tastile에서 보냄"
    private static let searchURL = "https://map.naver.com/p/search/"
    /// 경로 한 조각에 그대로 둘 수 있는 ASCII. `CharacterSet.alphanumerics`는 한글도 포함해 쓰지 않는다
    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    public static func place(_ place: PlaceSummary) -> String {
        [title(place), details(place), mapLink(place), signature].joined(separator: "\n")
    }

    public static func folder(_ folder: BookmarkFolder, places: [PlaceSummary]) -> String {
        self.folder(name: folder.name, emoji: folder.emoji, places: places)
    }

    /// 남의 공개 리스트도 같은 글로 보낸다
    public static func folder(name: String, emoji: String, places: [PlaceSummary]) -> String {
        let lines = places.enumerated().map { index, place in
            "\(index + 1). \(title(place)) · \(details(place))\n   \(mapLink(place))"
        }
        return (["\(emoji) \(name) (\(places.count)곳)"] + lines + [signature]).joined(separator: "\n")
    }

    private static func title(_ place: PlaceSummary) -> String {
        "\(CategoryLabel.emoji(for: place.category)) \(place.name)"
    }

    private static func details(_ place: PlaceSummary) -> String {
        [CategoryLabel.label(for: place.category), place.roadAddress].compactMap { $0 }.joined(separator: " · ")
    }

    private static func mapLink(_ place: PlaceSummary) -> String {
        let query = [place.name, place.roadAddress].compactMap { $0 }.joined(separator: " ")
        return searchURL + (query.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")
    }
}
