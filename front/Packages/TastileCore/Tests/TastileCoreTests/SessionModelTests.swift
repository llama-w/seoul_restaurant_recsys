import Testing
@testable import TastileCore

@MainActor
struct SessionModelTests {
    @Test func loginStoresBothTokensAndLogsIn() async {
        let api = FakeAPI(), store = FakeTokenStore()
        let session = SessionModel(api: api, tokens: store)
        #expect(!session.isLoggedIn)
        let ok = await session.login(email: "a@b.com", password: "pw123456")
        #expect(ok)
        #expect(session.isLoggedIn)
        #expect(store.accessToken() == "a")
        #expect(store.refreshToken() == "r")
        #expect(session.displayName == "a@b.com")
    }

    @Test func logoutClearsBoth() async {
        let store = FakeTokenStore(access: "a", refresh: "r", email: "a@b.com")
        let session = SessionModel(api: FakeAPI(), tokens: store)
        #expect(session.isLoggedIn)
        session.logout()
        #expect(!session.isLoggedIn)
        #expect(store.accessToken() == nil)
        #expect(store.refreshToken() == nil)
    }

    @Test func pastedDevTokenStoresAccessOnly() {
        let store = FakeTokenStore()
        let session = SessionModel(api: FakeAPI(), tokens: store)
        session.pasteDevToken("  dev.jwt.token \n")
        #expect(store.accessToken() == "dev.jwt.token")
        #expect(store.refreshToken() == nil)
        #expect(session.isLoggedIn)
        #expect(session.displayName == "붙여넣은 토큰")
    }

    @Test func blankDevTokenIsIgnored() {
        let session = SessionModel(api: FakeAPI(), tokens: FakeTokenStore())
        session.pasteDevToken("   ")
        #expect(!session.isLoggedIn)
    }

    @Test func restoresLoggedInStateFromStore() {
        let session = SessionModel(api: FakeAPI(), tokens: FakeTokenStore(access: "a", refresh: "r", email: "x@y.com"))
        #expect(session.isLoggedIn)
        #expect(session.displayName == "x@y.com")
    }

    @Test func signupThenLoginWithSameCredentials() async {
        let api = FakeAPI()
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        let ok = await session.signUp(email: "a@b.com", password: "pw123456")
        #expect(ok)
        #expect(api.signupCalls.count == 1)
        #expect(api.loginCalls.count == 1)
        #expect(api.loginCalls[0] == ("a@b.com", "pw123456"))
        #expect(session.isLoggedIn)
    }

    @Test func signupConflictSkipsLogin() async {
        let api = FakeAPI()
        api.signupResult = .failure(.client(errorCode: "AUTH_EMAIL_TAKEN", message: "x"))
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        let ok = await session.signUp(email: "a@b.com", password: "pw123456")
        #expect(!ok)
        #expect(api.loginCalls.isEmpty)
        #expect(session.message == "이미 가입된 이메일이에요")
    }

    @Test func invalidCredentialsShowsFixedMessageWithoutLogout() async {
        let api = FakeAPI()
        api.loginResult = .failure(.client(errorCode: "AUTH_INVALID_CREDENTIALS", message: "서버 문구"))
        let store = FakeTokenStore()
        let session = SessionModel(api: api, tokens: store)
        let ok = await session.login(email: "a@b.com", password: "wrong")
        #expect(!ok)
        #expect(session.message == "이메일 또는 비밀번호가 맞지 않아요")
        #expect(!session.reloginRequired)
    }

    @Test func signupValidationMessages() async {
        let api = FakeAPI()
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        api.signupResult = .failure(.client(errorCode: "AUTH_INVALID_EMAIL", message: ""))
        _ = await session.signUp(email: "x", password: "pw123456")
        #expect(session.message == "이메일 형식을 확인해 주세요")
        api.signupResult = .failure(.client(errorCode: "AUTH_INVALID_PASSWORD", message: ""))
        _ = await session.signUp(email: "a@b.com", password: "1")
        #expect(session.message == "비밀번호는 8자 이상 128자 이하로 입력해 주세요")
    }

    @Test func expireClearsTokensAndRaisesBanner() {
        let store = FakeTokenStore(access: "a", refresh: "r", email: "a@b.com")
        let session = SessionModel(api: FakeAPI(), tokens: store)
        session.expire()
        #expect(store.accessToken() == nil)
        #expect(!session.isLoggedIn)
        #expect(session.reloginRequired)
        session.dismissReloginBanner()
        #expect(!session.reloginRequired)
    }

    @Test func networkFailureShowsGenericMessage() async {
        let api = FakeAPI()
        api.loginResult = .failure(.upstream(message: "HTTP 502"))
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        _ = await session.login(email: "a@b.com", password: "pw123456")
        #expect(session.message == "잠시 후 다시 시도해 주세요")
    }

    // T6: 지도가 세션 변경을 알아채도록 토큰이 바뀔 때마다 revision이 오른다
    @Test func revisionBumpsOnEveryTokenChange() async {
        let api = FakeAPI()
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        var last = session.revision
        _ = await session.login(email: "a@b.com", password: "pw123456")
        #expect(session.revision > last); last = session.revision
        session.pasteDevToken("dev")
        #expect(session.revision > last); last = session.revision
        session.logout()
        #expect(session.revision > last); last = session.revision
        session.pasteDevToken("dev")
        last = session.revision
        session.expire()
        #expect(session.revision > last); last = session.revision
        api.loginResult = .failure(.client(errorCode: "AUTH_INVALID_CREDENTIALS", message: ""))
        _ = await session.login(email: "a@b.com", password: "x")
        session.pasteDevToken("   ")
        #expect(session.revision == last)
    }

    @Test func canSubmitNeedsEmailAndPassword() {
        #expect(SessionModel.canSubmit(email: "a@b.com", password: "pw"))
        #expect(!SessionModel.canSubmit(email: "  ", password: "pw"))
        #expect(!SessionModel.canSubmit(email: "a@b.com", password: ""))
    }

    @Test func loginTrimsEmailBeforeSending() async {
        let api = FakeAPI()
        let session = SessionModel(api: api, tokens: FakeTokenStore())
        _ = await session.login(email: "  a@b.com \n", password: "pw123456")
        #expect(api.loginCalls[0].0 == "a@b.com")
        #expect(session.displayName == "a@b.com")
    }
}
