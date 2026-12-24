import Foundation
import Testing
@testable import TastileCore

/// 공개 리스트 API (contracts/openapi/place-public-lists.yml): 요청과 응답 해석, 표시 값.
struct PublicListAPITests {
    private let base = URL(string: "http://localhost:9000")!
    private let root = "http://localhost:9000/api/v1/places"

    @Test func browseAndProfileRequestsNeedNoToken() {
        let first = Requests.publicLists(base: base, sort: .popular, cursor: nil)
        #expect(first.url?.absoluteString == "\(root)/public-lists?sort=popular")
        #expect(first.httpMethod == "GET")
        #expect(first.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(Requests.publicLists(base: base, sort: .recent, cursor: "cDox_-").url?.absoluteString
                == "\(root)/public-lists?sort=recent&cursor=cDox_-")
        #expect(Requests.publicProfile(base: base, userId: 7).url?.absoluteString == "\(root)/profiles/7")
    }

    @Test func detailSendsTheTokenOnlyWhenLoggedIn() {
        let guest = Requests.publicList(base: base, folderId: 3, token: nil)
        #expect(guest.url?.absoluteString == "\(root)/public-lists/3")
        #expect(guest.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(Requests.publicList(base: base, folderId: 3, token: "t")
            .value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func likeIsPutOrDeleteAndReportIsPost() {
        let like = Requests.setListLike(base: base, folderId: 3, liked: true, token: "t")
        #expect(like.httpMethod == "PUT")
        #expect(like.url?.absoluteString == "\(root)/public-lists/3/like")
        #expect(Requests.setListLike(base: base, folderId: 3, liked: false, token: "t").httpMethod == "DELETE")
        let report = Requests.reportList(base: base, folderId: 3, token: "t")
        #expect(report.httpMethod == "POST")
        #expect(report.url?.absoluteString == "\(root)/public-lists/3/report")
        #expect(report.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func decodesPageDetailAndProfile() throws {
        let card = #"{"folderId":3,"name":"부산","emoji":"🧳","owner":{"userId":7,"nickname":"맛집러"},"placeCount":2,"likeCount":5,"categories":["CAFE"]}"#
        let page = try decodeEnvelope(PublicListPage.self, from: Data(#"{"code":200,"result":{"items":[\#(card)],"nextCursor":null}}"#.utf8))
        #expect(page.items.map(\.folderId) == [3])
        #expect(page.items[0].owner == ListOwner(userId: 7, nickname: "맛집러"))
        #expect(page.nextCursor == nil)

        let detail = try decodeEnvelope(PublicListDetail.self, from: Data(#"{"code":200,"result":{"folderId":3,"name":"부산","emoji":"🧳","owner":{"userId":7,"nickname":"판다"},"likeCount":5,"liked":true,"mine":false,"places":[{"id":1,"name":"국수","category":"KOREAN","lat":37.5,"lng":127,"reviewCount":0,"ratingAvg":null,"roadAddress":null}]}}"#.utf8))
        #expect(detail.liked && !detail.mine)
        #expect(detail.places.map(\.name) == ["국수"])

        let profile = try decodeEnvelope(PublicProfile.self, from: Data(#"{"code":200,"result":{"userId":7,"nickname":"판다","level":3,"styleTitles":["SOLO","CAFE","NEW_ONE"],"popularTitles":["EVERYONES_GOURMET","WEEKLY_TOP","NEW_ONE"],"likeCount":61,"lists":[\#(card)]}}"#.utf8))
        #expect(profile.tasteLevel == .foodie)
        #expect(profile.tasteTitles == [.soloGourmet, .lover(category: "CAFE")])
        #expect(profile.popularBadges == ["⭐ 모두의 미식가", "🏆 이번 주 TOP 10"])
        #expect(profile.lists.map(\.folderId) == [3])
    }

    @Test func sharingAPublicListReadsLikeSharingAFolder() {
        let place = PlaceSummary(id: 1, name: "국수", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil)
        let folder = BookmarkFolder(id: 3, name: "부산", emoji: "🧳", visibility: .public, placeCount: 1, categories: [])
        #expect(ShareText.folder(name: "부산", emoji: "🧳", places: [place]) == ShareText.folder(folder, places: [place]))
    }
}
