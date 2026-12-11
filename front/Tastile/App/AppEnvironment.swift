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
    let naver = NaverAuth()

    init() {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "TastileAPIBaseURL") as? String) ?? ""
        let base = URL(string: raw.isEmpty ? "http://localhost:9000" : raw)!
        api = APIClient(baseURL: base)
        let tokens = KeychainTokenStore()
        session = SessionModel(api: api, tokens: tokens, webAuth: WebAuthSession())
        map = MapModel(api: api, session: session)
        location = LocationModel(map: map, provider: CoreLocationProvider())
    }
}
