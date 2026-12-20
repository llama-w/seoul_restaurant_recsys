import Foundation
import Testing
@testable import TastileCore

/// 공유 글 (spec/features/place-bookmark-folders.md "공유").
struct ShareTextTests {
    private let noodle = PlaceSummary(id: 1, name: "을지로 국수", category: "KOREAN", lat: 37.5, lng: 127,
                                      reviewCount: 0, ratingAvg: nil, roadAddress: "서울 중구 을지로 12")
    private let cafe = PlaceSummary(id: 2, name: "A&B?", category: "CAFE", lat: 37.5, lng: 127,
                                    reviewCount: 0, ratingAvg: nil)

    private let noodleLink = "https://map.naver.com/p/search/"
        + "%EC%9D%84%EC%A7%80%EB%A1%9C%20%EA%B5%AD%EC%88%98%20%EC%84%9C%EC%9A%B8%20%EC%A4%91%EA%B5%AC%20"
        + "%EC%9D%84%EC%A7%80%EB%A1%9C%2012"

    @Test func onePlaceIsFourLines() {
        #expect(ShareText.place(noodle) == """
        🍜 을지로 국수
        한식 · 서울 중구 을지로 12
        \(noodleLink)
        Tastile에서 보냄
        """.replacingOccurrences(of: "🍜", with: CategoryLabel.emoji(for: "KOREAN")))
    }

    @Test func aPlaceWithoutAddressSearchesTheNameOnlyAndEncodesReservedCharacters() {
        #expect(ShareText.place(cafe) == """
        \(CategoryLabel.emoji(for: "CAFE")) A&B?
        \(CategoryLabel.label(for: "CAFE"))
        https://map.naver.com/p/search/A%26B%3F
        Tastile에서 보냄
        """)
    }

    @Test func aFolderNumbersItsPlaces() {
        let folder = BookmarkFolder(id: 1, name: "부산 여행 맛집", emoji: "🧳", visibility: .private, placeCount: 2, categories: [])
        #expect(ShareText.folder(folder, places: [noodle, cafe]) == """
        🧳 부산 여행 맛집 (2곳)
        1. \(CategoryLabel.emoji(for: "KOREAN")) 을지로 국수 · 한식 · 서울 중구 을지로 12
           \(noodleLink)
        2. \(CategoryLabel.emoji(for: "CAFE")) A&B? · \(CategoryLabel.label(for: "CAFE"))
           https://map.naver.com/p/search/A%26B%3F
        Tastile에서 보냄
        """)
    }

    @Test func anEmptyFolderIsTitleAndSignature() {
        let folder = BookmarkFolder(id: 1, name: "빈 폴더", emoji: "📁", visibility: .public, placeCount: 0, categories: [])
        #expect(ShareText.folder(folder, places: []) == "📁 빈 폴더 (0곳)\nTastile에서 보냄")
    }
}
