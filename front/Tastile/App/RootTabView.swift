import SwiftUI

struct RootTabView: View {
    let env: AppEnvironment

    var body: some View {
        TabView {
            MapScreen(model: env.map, session: env.session, naver: env.naver)
                .tabItem { Label("지도", systemImage: "map") }
            Text("내 리뷰").tabItem { Label("내 리뷰", systemImage: "star") }
            Text("내 정보").tabItem { Label("내 정보", systemImage: "person") }
        }
        .tint(DesignTokens.warmOrange)
    }
}
