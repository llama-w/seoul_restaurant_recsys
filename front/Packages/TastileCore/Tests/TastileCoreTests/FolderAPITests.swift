import Foundation
import Testing
@testable import TastileCore

/// 폴더 요청과 응답 (contracts/openapi/place-bookmark-folders.yml).
struct FolderAPITests {
    private let base = URL(string: "http://gw.test")!
    private let root = "http://gw.test/api/v1/places/bookmark-folders"

    private func body(_ request: URLRequest) -> [String: String] {
        (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: String]) ?? [:]
    }

    private func check(_ request: URLRequest, _ method: String, _ url: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(request.httpMethod == method, sourceLocation: sourceLocation)
        #expect(request.url?.absoluteString == url, sourceLocation: sourceLocation)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t", sourceLocation: sourceLocation)
    }

    @Test func requestsFollowTheContract() {
        check(Requests.bookmarkFolders(base: base, token: "t"), "GET", root)
        let create = Requests.createBookmarkFolder(base: base, name: "부산", emoji: "🧳", visibility: .private, token: "t")
        check(create, "POST", root)
        #expect(body(create) == ["name": "부산", "emoji": "🧳", "visibility": "PRIVATE"])
        let update = Requests.updateBookmarkFolder(base: base, id: 3, name: "제주", emoji: "🍊", visibility: .public, token: "t")
        check(update, "PATCH", root + "/3")
        #expect(body(update) == ["name": "제주", "emoji": "🍊", "visibility": "PUBLIC"])
        check(Requests.deleteBookmarkFolder(base: base, id: 3, token: "t"), "DELETE", root + "/3")
        check(Requests.bookmarkFolderPlaces(base: base, folderId: 3, token: "t"), "GET", root + "/3/places")
        check(Requests.setFolderPlace(base: base, folderId: 3, placeId: 9, included: true, token: "t"), "PUT", root + "/3/places/9")
        check(Requests.setFolderPlace(base: base, folderId: 3, placeId: 9, included: false, token: "t"), "DELETE", root + "/3/places/9")
        check(Requests.bookmarkFolderIds(base: base, placeId: 9, token: "t"), "GET", "http://gw.test/api/v1/places/9/bookmark-folders")
    }

    @Test func folderListDecodes() throws {
        let json = #"{"code":200,"result":{"items":[{"id":1,"name":"부산","emoji":"🧳","visibility":"PUBLIC","placeCount":2,"categories":["CAFE","CAFE"]}]}}"#
        let folders = try decodeEnvelope(BookmarkFolderList.self, from: Data(json.utf8)).items
        #expect(folders == [BookmarkFolder(id: 1, name: "부산", emoji: "🧳", visibility: .public,
                                                placeCount: 2, categories: ["CAFE", "CAFE"])])
    }
}
