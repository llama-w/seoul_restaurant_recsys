import Foundation
import Testing
@testable import TastileCore

/// spec/features/auth-apple-login.md 인수 조건 17~20 (Core)
@MainActor
struct AccountDeletionTests {
    private func make(method: LoginMethod, apple: Result<AppleCredential?, Error> = .success(AppleCredential(identityToken: "id", authorizationCode: "fresh-code")),
                      api: FakeAPI = FakeAPI()) -> (SessionModel, FakeAppleProvider, FakeAPI, FakeTokenStore) {
        let store = FakeTokenStore(access: "a", refresh: "r", email: method == .email ? "me@x.com" : nil, method: method)
        let provider = FakeAppleProvider(apple)
        return (SessionModel(api: api, tokens: store, apple: provider), provider, api, store)
    }

    @Test func emailUserDeleteSendsNoBodyAndLogsOut() async {
        let (session, apple, api, store) = make(method: .email)
        let before = session.revision

        #expect(await session.deleteAccount() == .deleted)

        #expect(api.deleteMeCalls.map(\.code) == [nil])
        #expect(api.deleteMeCalls.first?.token == "a")
        #expect(apple.nonceHashes.isEmpty)
        #expect(!session.isLoggedIn && store.accessToken() == nil && store.refreshToken() == nil)
        #expect(session.revision == before + 1)
        #expect(session.notice == "계정을 삭제했어요")
        session.clearNotice()
        #expect(session.notice == nil)
    }

    @Test func kakaoUserDeleteDoesNotAskApple() async {
        let (session, apple, api, _) = make(method: .kakao)
        #expect(await session.deleteAccount() == .deleted)
        #expect(api.deleteMeCalls.map(\.code) == [nil])
        #expect(apple.nonceHashes.isEmpty)
    }

    @Test func appleUserDeleteAsksAppleAgainAndSendsTheFreshCode() async {
        let (session, apple, api, _) = make(method: .apple)
        #expect(await session.deleteAccount() == .deleted)
        #expect(apple.nonceHashes.count == 1)
        #expect(api.deleteMeCalls.map(\.code) == ["fresh-code"])
        #expect(!session.isLoggedIn)
    }

    @Test func appleUserCancellingTheSheetDoesNotCallTheServer() async {
        let (session, _, api, store) = make(method: .apple, apple: .success(nil))
        #expect(await session.deleteAccount() == .cancelled)
        #expect(api.deleteMeCalls.isEmpty)
        #expect(session.isLoggedIn && store.accessToken() == "a")
    }

    @Test func appleSheetErrorFailsWithoutCallingTheServer() async {
        let (session, _, api, store) = make(method: .apple, apple: .failure(APIError.network("x")))
        #expect(await session.deleteAccount() == .failed)
        #expect(api.deleteMeCalls.isEmpty)
        #expect(store.accessToken() == "a")
    }

    @Test(arguments: [APIError.upstream(message: "boom"), APIError.network("offline"), APIError.client(errorCode: "AUTH_APPLE_INVALID_CODE", message: "")])
    func serverFailureKeepsTheTokens(error: APIError) async {
        let api = FakeAPI()
        api.deleteMeResult = .failure(error)
        let (session, _, _, store) = make(method: .email, api: api)

        #expect(await session.deleteAccount() == .failed)

        #expect(session.isLoggedIn && store.accessToken() == "a" && store.refreshToken() == "r")
        #expect(session.notice == nil)
    }

    @Test func deletionFailureMessageIsFixed() {
        #expect(SessionModel.deletionFailedMessage == "계정을 삭제하지 못했어요. 다시 시도해 주세요")
        #expect(SessionModel.deletedNotice == "계정을 삭제했어요")
    }
}
