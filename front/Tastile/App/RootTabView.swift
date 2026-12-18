import SwiftUI

struct RootTabView: View {
    enum Tab: Hashable { case map, bookmarks, me }

    let env: AppEnvironment

    init(env: AppEnvironment) {
        self.env = env
        NavBarStyle.apply()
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
                .padding(.bottom, DesignTokens.Size.tabBarClearance)
                .animation(.easeOut(duration: DesignTokens.Motion.fast), value: env.bookmarks.message)
        }
    }

    private static let items = [
        CustomTabBar.Item(id: "map", title: "지도", icon: "map", selectedIcon: "map.fill"),
        CustomTabBar.Item(id: "bookmarks", title: "즐겨찾기", icon: "heart", selectedIcon: "heart.fill"),
        CustomTabBar.Item(id: "me", title: "내 정보", icon: "person", selectedIcon: "person.fill"),
    ]

    private static func id(_ tab: Tab) -> String {
        switch tab {
        case .map: "map"
        case .bookmarks: "bookmarks"
        case .me: "me"
        }
    }

    private static func tab(_ id: String) -> Tab {
        switch id {
        case "bookmarks": .bookmarks
        case "me": .me
        default: .map
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            MapScreen(model: env.map, location: env.location, session: env.session, naver: env.naver, api: env.api,
                      bookmarks: env.bookmarks, onLogin: { showsLogin = true })
                                .tag(Tab.map).toolbar(.hidden, for: .tabBar)
            BookmarksScreen(bookmarks: env.bookmarks, session: env.session, map: env.map, naver: env.naver, api: env.api,
                            onLogin: { showsLogin = true }, onShowMap: { tab = .map })
                                .tag(Tab.bookmarks).toolbar(.hidden, for: .tabBar)
            MyInfoScreen(session: env.session, profile: env.profile, myReviews: env.myReviews, bookmarks: env.bookmarks,
                         map: env.map, naver: env.naver, api: env.api,
                         onLogin: { showsLogin = true }, onShowMap: { tab = .map })
                                .tag(Tab.me).toolbar(.hidden, for: .tabBar)
        }
        .tint(DesignTokens.warmOrange)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CustomTabBar(items: Self.items, selectedID: Self.id(tab)) { tab = Self.tab($0) }
        }
        .fullScreenCover(isPresented: $showsLogin) {
            LoginScreen(session: env.session, onShowMap: {
                showsLogin = false
                tab = .map
            })
        }
    }
}
