import SwiftUI

struct RootTabView: View {
    enum Tab: Hashable { case map, reviews, me }

    let env: AppEnvironment
    @State private var tab: Tab = .map
    @State private var showsLogin = false

    var body: some View {
        ZStack {
            tabs
            // 온보딩은 덮개 화면이 아니라 위에 얹는다: 로그인 화면이 닫히는 중에도 이어서 보인다
            if env.onboarding.isPresented {
                OnboardingScreen(model: env.onboarding)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // 앱이 켜질 때와 로그인·로그아웃 때 온보딩이 필요한지 본다
        .task(id: env.session.revision) { await env.onboarding.check() }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            MapScreen(model: env.map, location: env.location, session: env.session, naver: env.naver, api: env.api,
                      onLogin: { showsLogin = true })
                .tabItem { Label("지도", systemImage: "map") }
                .tag(Tab.map)
            Text("내 리뷰").tabItem { Label("내 리뷰", systemImage: "star") }
                .tag(Tab.reviews)
            MyInfoScreen(session: env.session, profile: env.profile, api: env.api, onLogin: { showsLogin = true })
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
