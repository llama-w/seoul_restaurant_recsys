import Testing
import Foundation
@testable import TastileCore

struct SearchAPITests {
    @Test func searchRequestEncodesQueryIncludingPlusAndAmpersand() {
        let r = Requests.search(base: URL(string: "http://gw.test")!, query: "강남 a+b&c=%")
        let url = r.url!.absoluteString
        #expect(url.hasPrefix("http://gw.test/api/v1/places/search?q="))
        #expect(URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "강남 a+b&c=%")
        #expect(url.contains("%2B"))
        #expect(!url.contains("&c="))
        #expect(r.httpMethod == "GET")
        #expect(r.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func decodesItemsOfEachTypeAndUnknownType() throws {
        let json = """
        {"code":200,"result":{"items":[
          {"type":"STATION","title":"강남역","subtitle":"근처","lat":37.4986,"lng":127.0281,"place":null},
          {"type":"AREA","title":"강남구 역삼동","subtitle":null,"lat":37.5,"lng":127.03,"place":null},
          {"type":"PLACE","title":"명동교자","subtitle":"서울특별시 중구 명동10길 29","lat":37.56,"lng":126.98,
           "place":{"id":7,"name":"명동교자","category":"KOREAN","lat":37.56,"lng":126.98,"reviewCount":3,"ratingAvg":4.5,
                    "roadAddress":"서울특별시 중구 명동10길 29"}},
          {"type":"BUILDING","title":"새 종류","subtitle":null,"lat":37.5,"lng":127.0,"place":null}
        ]}}
        """
        let items = try decodeEnvelope(SearchResult.self, from: Data(json.utf8)).items
        #expect(items.map(\.type) == [.station, .area, .place, .unknown("BUILDING")])
        #expect(items[0].subtitle == "근처")
        #expect(items[1].subtitle == nil)
        #expect(items[2].place?.id == 7)
        #expect(items[2].place?.roadAddress == "서울특별시 중구 명동10길 29")
        #expect(items[0].coordinate == Coordinate(lat: 37.4986, lng: 127.0281))
    }

    @Test func zoomByResultType() {
        #expect(SearchItem.Kind.area.zoom == 15)
        #expect(SearchItem.Kind.station.zoom == 15)
        #expect(SearchItem.Kind.address.zoom == 17)
        #expect(SearchItem.Kind.place.zoom == 17)
        #expect(SearchItem.Kind.unknown("X").zoom == 15)
    }
}

@MainActor
struct SearchModelTests {
    @MainActor struct Rig {
        let api = FakeAPI()
        let clock = ManualClock()
        let model: SearchModel
        init() { model = SearchModel(api: api, clock: clock) }
    }

    @Test func debouncesTypingIntoOneCallWithLastText() async {
        let rig = Rig()
        rig.api.searchHandler = { q in [SearchItem(type: .area, title: q, subtitle: nil, lat: 0, lng: 0, place: nil)] }
        rig.model.update(query: "강남")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(200))
        rig.model.update(query: "강남역")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(299))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.api.searchCalls.isEmpty)
        rig.clock.advance(by: .milliseconds(1))
        await waitUntil { rig.model.state != .loading && rig.model.state != .idle }
        #expect(rig.api.searchCalls == ["강남역"])
        #expect(rig.model.state == .results([SearchItem(type: .area, title: "강남역", subtitle: nil, lat: 0, lng: 0, place: nil)]))
    }

    @Test func newInputCancelsInFlightRequestAndIgnoresItsLateResult() async {
        let rig = Rig()
        let gate = MapModelTests.Gate()
        rig.api.searchHandler = { q in
            if q == "을지로" { await gate.wait(); return [SearchItem(type: .area, title: "늦은 결과", subtitle: nil, lat: 0, lng: 0, place: nil)] }
            return [SearchItem(type: .area, title: q, subtitle: nil, lat: 0, lng: 0, place: nil)]
        }
        rig.model.update(query: "을지로")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.searchCalls.count == 1 }
        rig.model.update(query: "역삼동")
        await waitUntil { gate.firstCancelled }
        #expect(gate.firstCancelled)
        gate.open()
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.searchCalls.count == 2 && rig.model.state != .loading }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.model.state.items.map(\.title) == ["역삼동"])
    }

    @Test func fewerThanTwoCharactersMakesNoCallAndClears() async {
        let rig = Rig()
        for q in ["", " ", "강", "  강 "] {
            rig.model.update(query: q)
        }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.clock.pendingSleepers == 0)
        rig.clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.api.searchCalls.isEmpty)
        #expect(rig.model.state == .idle)
    }

    @Test func shorteningBelowTwoCancelsPendingSearch() async {
        let rig = Rig()
        rig.model.update(query: "강남")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.model.update(query: "강")
        await waitUntil { rig.clock.pendingSleepers == 0 }
        rig.clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.api.searchCalls.isEmpty)
        #expect(rig.model.state == .idle)
    }

    @Test func sendsNormalizedTextAndSkipsOverFiftyCharacters() async {
        let rig = Rig()
        rig.model.update(query: "  강남구   역삼동 ")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.api.searchCalls.count == 1 }
        #expect(rig.api.searchCalls == ["강남구 역삼동"])
        rig.model.update(query: String(repeating: "가", count: 51))
        try? await Task.sleep(for: .milliseconds(20))
        rig.clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.api.searchCalls.count == 1)
    }

    @Test func emptyResultIsEmptyState() async {
        let rig = Rig()
        rig.api.searchHandler = { _ in [] }
        rig.model.update(query: "없는곳")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.state == .empty }
        #expect(rig.model.state == .empty)
        #expect(SearchModel.State.empty.message == "검색 결과가 없어요")
    }

    @Test func errorIsFailedStateAndRetrySearchesAgainWithoutDebounce() async {
        let rig = Rig()
        let fail = Flag(true)
        rig.api.searchHandler = { q in
            if fail.value { throw APIError.upstream(message: "boom") }
            return [SearchItem(type: .area, title: q, subtitle: nil, lat: 0, lng: 0, place: nil)]
        }
        rig.model.update(query: "을지로")
        await waitUntil { rig.clock.pendingSleepers == 1 }
        rig.clock.advance(by: .milliseconds(300))
        await waitUntil { rig.model.state == .failed }
        #expect(rig.model.state == .failed)
        #expect(SearchModel.State.failed.message == "검색하지 못했어요")
        fail.value = false
        rig.model.retry()
        await waitUntil { rig.model.state.items.count == 1 }
        #expect(rig.api.searchCalls == ["을지로", "을지로"])
        #expect(rig.clock.pendingSleepers == 0)
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: Bool
    init(_ value: Bool) { raw = value }
    var value: Bool {
        get { lock.withLock { raw } }
        set { lock.withLock { raw = newValue } }
    }
}

struct PlaceRankTests {
    @Test func placeFromSearchHasNoRankButRecommendItemsDo() throws {
        let json = """
        {"code":200,"result":{"strategy":"popularity","items":[
          {"id":1,"name":"a","category":"KOREAN","lat":37.5,"lng":127.0,"reviewCount":0,"ratingAvg":null}]}}
        """
        #expect(try decodeRecommend(Data(json.utf8)).items[0].hasRank)
        let fromSearch = PlaceSummary(id: 7, name: "명동교자", category: "KOREAN", lat: 37.56, lng: 126.98, reviewCount: 0, ratingAvg: nil)
        #expect(!fromSearch.hasRank)
    }

}

@MainActor
struct SearchPlacesOnlyTests {
    @Test func placesOnlyKeepsOnlyPlaceResults() async {
        let api = FakeAPI()
        let clock = ManualClock()
        let model = SearchModel(api: api, clock: clock, placesOnly: true)
        let p = PlaceSummary(id: 7, name: "비진도", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 1, ratingAvg: 4, rank: 1)
        api.searchHandler = { _ in [
            SearchItem(type: .station, title: "강남역", subtitle: nil, lat: 0, lng: 0, place: nil),
            SearchItem(type: .area, title: "강남구", subtitle: nil, lat: 0, lng: 0, place: nil),
            SearchItem(type: .place, title: "비진도", subtitle: nil, lat: 37.5, lng: 127, place: p),
        ] }
        model.update(query: "비진")
        await waitUntil { clock.pendingSleepers == 1 }
        clock.advance(by: .milliseconds(300))
        await waitUntil { !model.state.items.isEmpty }
        #expect(model.state.items.map(\.type) == [.place])
    }

    @Test func placesOnlyWithNoPlaceResultIsEmpty() async {
        let api = FakeAPI()
        let clock = ManualClock()
        let model = SearchModel(api: api, clock: clock, placesOnly: true)
        api.searchHandler = { _ in [SearchItem(type: .area, title: "강남구", subtitle: nil, lat: 0, lng: 0, place: nil)] }
        model.update(query: "강남")
        await waitUntil { clock.pendingSleepers == 1 }
        clock.advance(by: .milliseconds(300))
        await waitUntil { model.state == .empty }
        #expect(model.state == .empty)
    }
}
