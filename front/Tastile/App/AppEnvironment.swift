import Foundation
import Observation
import TastileCore

/// 의존성 조립 (포트 ← 어댑터). 화면은 여기서 만든 모델만 받는다.
@MainActor
final class AppEnvironment {
    let api: APIClient
    let session: SessionModel
    let recommend: RecommendModel
    let map: MapModel
    let location: LocationModel
    let naver = NaverAuth()
    let onboarding: OnboardingModel
    let profile: ProfileModel
    let bookmarks: BookmarkModel
    let myReviews: MyReviewsModel
    let folders: FolderModel
    let publicLists: PublicListsModel
    let listLikes: PublicLikesModel
    /// Apple 로그인 버튼을 보일지 (xcconfig `APPLE_SIGN_IN`, auth-apple-login.md 결정 6)
    let appleSignInEnabled: Bool

    init() {
        // XCUITest가 서버가 꺼진 상태를 만들 때 쓴다
        let override = ProcessInfo.processInfo.environment["TASTILE_API_BASE_URL"]
        let raw = override ?? (Bundle.main.object(forInfoDictionaryKey: "TastileAPIBaseURL") as? String) ?? ""
        let base = URL(string: raw.isEmpty ? "http://localhost:9000" : raw)!
        api = APIClient(baseURL: base)
        let tokens = KeychainTokenStore()
        let flag = (Bundle.main.object(forInfoDictionaryKey: "TastileAppleSignIn") as? String) ?? "NO"
        var apple: AppleCredentialProvider = AppleSignInProvider()
        var appleFlag = flag
        #if DEBUG
        // UI 테스트: 스위치와 Apple 창을 실행 환경으로 바꾼다
        let environment = ProcessInfo.processInfo.environment
        appleFlag = environment["TASTILE_APPLE_SIGN_IN"] ?? flag
        if let mode = environment["TASTILE_UITEST_APPLE"] { apple = UITestAppleProvider(mode: mode) }
        #endif
        appleSignInEnabled = appleFlag == "YES"
        session = SessionModel(api: api, tokens: tokens, webAuth: WebAuthSession(), apple: apple)
        let recommend = RecommendModel(api: api, session: session, store: UserDefaultsAreaStore())
        self.recommend = recommend
        let map = MapModel(api: api, session: session)
        self.map = map
        location = LocationModel(map: map, provider: CoreLocationProvider())
        // 온보딩을 마치거나 취향을 바꾸면 추천과 지도를 다시 불러 바로 반영한다
        onboarding = OnboardingModel(api: api, session: session, onFinished: { recommend.load(); map.reload() })
        profile = ProfileModel(api: api, session: session, onTasteSaved: { recommend.load(); map.reload() })
        // 즐겨찾기를 바꾸면 맛집 리스트나 지도로 돌아올 때 다시 부른다 (place-bookmarks.md)
        let bookmarks = BookmarkModel(api: api, session: session, onChanged: { recommend.markStale(); map.markStale() })
        self.bookmarks = bookmarks
        let publicLists = PublicListsModel(api: api)
        self.publicLists = publicLists
        listLikes = PublicLikesModel(api: api, session: session)
        listLikes.onChanged = { publicLists.setLikeCount(folderId: $0, $1) }
        // 폴더에 넣으면 저장도 된다: 저장 목록을 다시 받는다
        let folders = FolderModel(api: api, session: session, onPlaceSaved: {
            recommend.markStale()
            map.markStale()
            Task { await bookmarks.load() }
        }, onChanged: { publicLists.markStale() })
        self.folders = folders
        // 하트를 켜면 `폴더에 넣기` 창, 끄면 서버가 모든 폴더에서 빼므로 다시 받는다
        bookmarks.onSaved = { folders.pick($0) }
        bookmarks.onChanged = {
            recommend.markStale()
            map.markStale()
            publicLists.markStale() // 저장을 풀면 공개 폴더에서도 빠진다
            Task { await folders.load() }
        }
        myReviews = MyReviewsModel(api: api, session: session)
    }
}
