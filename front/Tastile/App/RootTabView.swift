import SwiftUI

struct RootTabView: View {
    enum Tab: Hashable { case map, reviews, me }

    let env: AppEnvironment
    @State private var tab: Tab = .map
    @State private var showsLogin = false

    var body: some View {
        TabView(selection: $tab) {
            MapScreen(model: env.map, location: env.location, session: env.session, naver: env.naver, api: env.api,
                      onLogin: { showsLogin = true })
                .tabItem { Label("지도", systemImage: "map") }
                .tag(Tab.map)
            Text("내 리뷰").tabItem { Label("내 리뷰", systemImage: "star") }
                .tag(Tab.reviews)
            MyInfoScreen(session: env.session, api: env.api, onLogin: { showsLogin = true })
                .tabItem { Label("내 정보", systemImage: "person") }
                .tag(Tab.me)
        }
        .tint(DesignTokens.warmOrange)
        .fullScreenCover(isPresented: $showsLogin) {
            LoginScreen(session: env.session, onShowMap: {
                showsLogin = false
                tab = .map
            })
        }
    }
}
