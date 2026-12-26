import Testing
import Foundation
@testable import TastileCore

/// 가게 상세의 메뉴 카드 (spec/features/place-menus.md)
struct PlaceMenusTests {
    private func menus(_ count: Int) -> PlaceMenus {
        PlaceMenus(names: (1...count).map { "메뉴\($0)" }, source: "서울관광재단", asOf: "2022")
    }

    @Test func requestIsGetWithoutLogin() {
        let r = Requests.place(base: URL(string: "http://localhost:9000")!, placeId: 913)
        #expect(r.httpMethod == "GET")
        #expect(r.url?.absoluteString == "http://localhost:9000/api/v1/places/913")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func decodesMenuNamesInOrderWithSource() throws {
        let detail = try decodeEnvelope(PlaceDetail.self, from: Data("""
        {"code":200,"result":{"place":{"id":913},"menus":{"items":[{"name":"굴밥","price":9000},{"name":"굴전","price":null}],"source":"서울관광재단","asOf":"2022"}}}
        """.utf8))
        #expect(detail.menus == PlaceMenus(names: ["굴밥", "굴전"], source: "서울관광재단", asOf: "2022"))
    }

    @Test func decodesNoMenus() throws {
        let detail = try decodeEnvelope(PlaceDetail.self, from: Data("""
        {"code":200,"result":{"place":{"id":913},"menus":{"items":[],"source":null,"asOf":null}}}
        """.utf8))
        #expect(detail.menus == .none)
    }

    @Test func elevenMenusShowTenAndTheMoreButton() {
        let m = menus(11)
        #expect(m.visible(expanded: false) == (1...10).map { "메뉴\($0)" })
        #expect(m.moreLabel(expanded: false) == "메뉴 11개 모두 보기")
        #expect(m.visible(expanded: true).count == 11)
        #expect(m.moreLabel(expanded: true) == nil)
    }

    @Test func tenMenusHaveNoMoreButton() {
        #expect(menus(10).visible(expanded: false).count == 10)
        #expect(menus(10).moreLabel(expanded: false) == nil)
    }

    @Test func footnoteTellsTheYearAndSource() {
        #expect(menus(1).footnote == "2022년 자료라 지금과 다를 수 있어요 · 서울관광재단")
    }

    @Test func loadsForThePlaceAndIsEmptyWhenItFails() async {
        let api = FakeAPI()
        api.menusResult = .success(menus(2))
        #expect(await PlaceMenus.load(api: api, placeId: 913) == menus(2))
        #expect(api.menusCalls == [913])
        api.menusResult = .failure(.network("x"))
        #expect(await PlaceMenus.load(api: api, placeId: 913).isEmpty)
    }
}
