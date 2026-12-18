import SwiftUI

struct RootTabView: View {
    enum Tab: Hashable { case map, bookmarks, me }

    let env: AppEnvironment

    init(env: AppEnvironment) {
        self.env = env
        TabBarStyle.apply()
    }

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
        // 앱이 켜질 때와 로그인·로그아웃 때 온보딩이 필요한지 보고, 즐겨찾기를 불러온다(로그아웃이면 비운다)
        .task(id: env.session.revision) { await env.onboarding.check() }
        .task(id: env.session.revision) { await env.bookmarks.load() }
        // 하트 저장·해제 실패 문구 (어느 탭에서든 탭 바 위에)
        .overlay(alignment: .bottom) {
            BookmarkToast(bookmarks: env.bookmarks)
                .padding(.bottom, 96)
                .animation(.easeOut(duration: DesignTokens.Motion.fast), value: env.bookmarks.message)
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            MapScreen(model: env.map, location: env.location, session: env.session, naver: env.naver, api: env.api,
                      bookmarks: env.bookmarks, onLogin: { showsLogin = true })
                .tabItem { Label("지도", systemImage: tab == .map ? "map.fill" : "map") }
                .tag(Tab.map)
            BookmarksScreen(bookmarks: env.bookmarks, session: env.session, map: env.map, naver: env.naver, api: env.api,
                            onLogin: { showsLogin = true }, onShowMap: { tab = .map })
                .tabItem { Label("즐겨찾기", systemImage: tab == .bookmarks ? "heart.fill" : "heart") }
                .tag(Tab.bookmarks)
            MyInfoScreen(session: env.session, profile: env.profile, myReviews: env.myReviews, bookmarks: env.bookmarks,
                         map: env.map, naver: env.naver, api: env.api,
                         onLogin: { showsLogin = true }, onShowMap: { tab = .map })
                .tabItem { Label("내 정보", systemImage: tab == .me ? "person.fill" : "person") }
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
