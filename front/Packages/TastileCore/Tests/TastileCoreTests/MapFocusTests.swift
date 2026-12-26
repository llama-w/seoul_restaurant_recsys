import Testing
@testable import TastileCore

/// 즐겨찾기 가게를 지도에서 고르기 (spec/features/front-meok-levels-hero.md)
@MainActor
struct MapFocusTests {
    let bounds = Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57)

    private func place(_ id: Int, _ category: String = "KOREAN") -> PlaceSummary {
        PlaceSummary(id: id, name: "가게\(id)", category: category, lat: 37.55, lng: 126.98, reviewCount: 0, ratingAvg: nil)
    }

    private func model(api: FakeAPI, items: [PlaceSummary] = []) -> MapModel {
        api.recommendHandler = { _, _ in RecommendResult(strategy: .popularity, items: items) }
        return MapModel(api: api, session: SessionModel(api: api, tokens: FakeTokenStore()), clock: ManualClock())
    }

    @Test func focusMovesTheCameraAtZoom16AndSelects() {
        let model = model(api: FakeAPI())
        model.focus(on: place(7))
        #expect(model.cameraRequest?.center == Coordinate(lat: 37.55, lng: 126.98))
        #expect(model.cameraRequest?.zoom == 16)
        #expect(model.selectedPlaceId == 7)
        #expect(model.selectedItem == place(7))
        #expect(model.listItems.map(\.id) == [7])
        #expect(model.hasUserMoved)
        #expect(model.focusCount == 1)
    }

    @Test func focusClearsAFilterThatHidesThePlaceAndReloads() async {
        let api = FakeAPI()
        let model = model(api: api)
        model.reload(bounds: bounds)
        model.selectCategory("CAFE")
        await waitUntil { api.recommendCalls.count >= 1 }
        model.focus(on: place(7, "KOREAN"))
        #expect(model.selectedCategory == nil)
        await waitUntil { api.recommendCategories.last == .some(nil) }
        #expect(api.recommendCategories.last == .some(nil))
    }

    @Test func focusKeepsAFilterThatShowsThePlace() {
        let model = model(api: FakeAPI())
        model.selectCategory("CAFE")
        model.focus(on: place(7, "CAFE"))
        #expect(model.selectedCategory == "CAFE")
    }

    @Test func focusedPlaceStaysSelectedAndFirstWhenResultsDoNotHaveIt() async {
        let api = FakeAPI()
        let model = model(api: api, items: [place(1), place(2)])
        model.focus(on: place(7))
        model.cameraIdle(bounds: bounds)
        model.reload(bounds: bounds)
        await waitUntil { model.items.count == 3 }
        #expect(model.items.map(\.id) == [7, 1, 2])
        #expect(model.selectedPlaceId == 7)
    }

    @Test func focusedPlaceMovesToTheFrontWhenResultsHaveIt() async {
        let api = FakeAPI()
        let model = model(api: api, items: [place(1), place(7)])
        model.focus(on: place(7))
        model.reload(bounds: bounds)
        await waitUntil { !model.isLoading }
        #expect(model.items.map(\.id) == [7, 1])
    }

    @Test func focusIsForgottenAfterTheUserMovesTheMap() async {
        let api = FakeAPI()
        let model = model(api: api, items: [place(1)])
        model.focus(on: place(7))
        model.userMovedMap()
        model.reload(bounds: bounds)
        await waitUntil { !model.isLoading }
        #expect(model.items.map(\.id) == [1])
        #expect(model.selectedPlaceId == nil)
    }

    @Test func selectingAnotherPlaceForgetsTheFocus() async {
        let api = FakeAPI()
        let model = model(api: api, items: [place(1)])
        model.focus(on: place(7))
        model.select(placeId: 1)
        model.reload(bounds: bounds)
        await waitUntil { !model.isLoading }
        #expect(model.items.map(\.id) == [1])
    }
}
