import XCTest
import TastileCore
@testable import Tastile

final class KeychainTokenStoreTests: XCTestCase {
    private let service = "com.llamaw.tastile.tests"
    private let suite = "com.llamaw.tastile.tests.defaults"

    private func makeStore() -> KeychainTokenStore {
        KeychainTokenStore(service: service, defaults: UserDefaults(suiteName: suite)!)
    }

    override func setUp() { makeStore().clear() }
    override func tearDown() { makeStore().clear() }

    func testSaveReadClear() {
        let store = makeStore()
        XCTAssertNil(store.accessToken())
        store.save(access: "a1", refresh: "r1", email: "a@b.com")
        XCTAssertEqual(store.accessToken(), "a1")
        XCTAssertEqual(store.refreshToken(), "r1")
        XCTAssertEqual(store.email(), "a@b.com")
        store.clear()
        XCTAssertNil(store.accessToken())
        XCTAssertNil(store.refreshToken())
        XCTAssertNil(store.email())
    }

    func testNewInstanceReadsSameValues() {
        makeStore().save(access: "a2", refresh: "r2", email: nil)
        let reopened = makeStore()
        XCTAssertEqual(reopened.accessToken(), "a2")
        XCTAssertEqual(reopened.refreshToken(), "r2")
    }

    func testSaveWithoutRefreshRemovesOldRefresh() {
        let store = makeStore()
        store.save(access: "a", refresh: "r", email: "a@b.com")
        store.save(access: "dev", refresh: nil, email: nil)
        XCTAssertEqual(store.accessToken(), "dev")
        XCTAssertNil(store.refreshToken())
        XCTAssertNil(store.email())
    }

    func testKakaoFlagPersistsAndIsClearedByLogoutOrEmailLogin() {
        let store = makeStore()
        XCTAssertFalse(store.isKakao())
        store.save(access: "ka", refresh: "kr", email: nil, kakao: true)
        XCTAssertTrue(makeStore().isKakao())
        XCTAssertNil(makeStore().email())
        store.save(access: "a", refresh: "r", email: "a@b.com")
        XCTAssertFalse(makeStore().isKakao())
        store.save(access: "ka", refresh: "kr", email: nil, kakao: true)
        store.clear()
        XCTAssertFalse(makeStore().isKakao())
    }
}
