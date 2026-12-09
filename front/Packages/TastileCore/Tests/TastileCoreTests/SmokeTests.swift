import Testing
@testable import TastileCore

@Test func packageLoads() {
    #expect(String(describing: TastileCore.self) == "TastileCore")
}
