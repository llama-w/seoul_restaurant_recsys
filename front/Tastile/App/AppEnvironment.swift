import Foundation
import Observation
import TastileCore

/// 의존성 조립 (포트 ← 어댑터). 화면은 여기서 만든 모델만 받는다.
@MainActor
final class AppEnvironment {
    let api: APIClient
    let session: SessionModel
    let map: MapModel
    let location: LocationModel
    let onboarding: OnboardingModel
    let profile: ProfileModel
    let bookmarks: BookmarkModel
    let myReviews: MyReviewsModel
    let naver = NaverAuth()

    init() {
        // XCUITest가 서버가 꺼진 상태를 만들 때 쓴다
        let override = ProcessInfo.processInfo.environment["TASTILE_API_BASE_URL"]
        let raw = override ?? (Bundle.main.object(forInfoDictionaryKey: "TastileAPIBaseURL") as? String) ?? ""
        let base = URL(string: raw.isEmpty ? "http://localhost:9000" : raw)!
        api = APIClient(baseURL: base)
        let tokens = KeychainTokenStore()
        session = SessionModel(api: api, tokens: tokens, webAuth: WebAuthSession())
        map = MapModel(api: api, session: session)
        location = LocationModel(map: map, provider: CoreLocationProvider())
        // 온보딩을 마치거나 취향을 바꾸면 지도를 다시 불러 바로 반영한다
        let map = map
        onboarding = OnboardingModel(api: api, session: session, onFinished: { map.reload() })
        profile = ProfileModel(api: api, session: session, onTasteSaved: { map.reload() })
        // 즐겨찾기를 바꾸면 지도로 돌아올 때 다시 부른다 (place-bookmarks.md)
        bookmarks = BookmarkModel(api: api, session: session, onChanged: { map.markStale() })
        myReviews = MyReviewsModel(api: api, session: session)
    }
}
