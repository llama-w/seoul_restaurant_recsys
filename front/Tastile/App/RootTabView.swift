import SwiftUI
import TastileCore

struct RootTabView: View {
    enum Tab: String { case lists, map, records }

    let env: AppEnvironment

    init(env: AppEnvironment) {
        self.env = env
        NavBarStyle.apply()
    }

    @State private var tab: Tab = .lists
    @State private var recordsSegment: RecordsSegment = .diary
    @State private var showsLogin = false
    @State private var foldersRequest = 0
    @State private var showsProfile = false
    /// 프로필 시트가 다 닫힌 뒤 로그인 화면을 띄운다 (시트 위에는 겹쳐 띄울 수 없다)
    @State private var loginAfterProfile = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    /// `-ShowDeveloperSection YES` 실행 인자로 처음부터 보이게 하고, 로그인 전에도 프로필을 열 수 있다 (UI 테스트)
    private static let forcesDeveloper = UserDefaults.standard.bool(forKey: "ShowDeveloperSection")
    @State private var developer = DeveloperUnlock(forced: forcesDeveloper)
    #endif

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
        .task(id: env.session.revision) { await env.folders.load() }
        // 리뷰를 쓰기 전 개수를 알아야 등급이 올랐는지 알 수 있다
        .task(id: env.session.revision) { await env.myReviews.load() }
        // 승급했거나 칭호를 얻었을 때 가운데 카드
        .overlay {
            ZStack {
                if let celebration = env.myReviews.celebration {
                    CelebrationCard(celebration: celebration) { env.myReviews.dismissCelebration() }
                        .id(celebration) // 다음 카드는 2초를 새로 센다
                        .transition(reduceMotion ? .opacity
                                    : .scale(scale: DesignTokens.Size.levelUpScale).combined(with: .opacity))
                }
            }
            .animation(.spring(response: DesignTokens.Motion.sheet), value: env.myReviews.celebration)
        }
        // 계정을 지우면 맛집 리스트 탭으로 돌아가 "계정을 삭제했어요" (auth-apple-login.md 흐름: 계정 삭제 6)
        .onChange(of: env.session.notice) { _, notice in
            if notice != nil { tab = .lists }
        }
        .overlay(alignment: .bottom) {
            SessionNoticeToast(session: env.session)
                .padding(.bottom, DesignTokens.Size.tabBarClearance)
                .animation(.easeOut(duration: DesignTokens.Motion.fast), value: env.session.notice)
        }
        // 하트 저장·해제 실패 문구 (어느 탭에서든 탭 바 위에)
        .overlay(alignment: .bottom) {
            BookmarkToast(bookmarks: env.bookmarks)
                .padding(.bottom, DesignTokens.Size.tabBarClearance)
                .animation(.easeOut(duration: DesignTokens.Motion.fast), value: env.bookmarks.message)
        }
    }

    private static let items = [
        CustomTabBar.Item(id: Tab.lists.rawValue, title: "맛집 리스트", icon: "heart.text.square",
                          selectedIcon: "heart.text.square.fill"),
        CustomTabBar.Item(id: Tab.map.rawValue, title: "지도", icon: "map", selectedIcon: "map.fill"),
        CustomTabBar.Item(id: Tab.records.rawValue, title: "일기장", icon: "book.closed", selectedIcon: "book.closed.fill"),
    ]

    /// 일기를 쓰거나 고친 뒤: 추천과 지도는 다음에 그 탭을 열 때 다시 부른다
    private func reviewed() {
        env.recommend.markStale()
        env.map.reviewed()
        env.myReviews.reviewed()
    }

    private func showFolders() {
        recordsSegment = .saved
        foldersRequest += 1
        tab = .records
    }

    private func openProfile() {
        var opensSheet = env.session.isLoggedIn
        #if DEBUG
        opensSheet = opensSheet || Self.forcesDeveloper
        #endif
        if opensSheet { showsProfile = true } else { showsLogin = true }
    }

    private var profileSheet: some View {
        let login = {
            loginAfterProfile = true
            showsProfile = false
        }
        #if DEBUG
        return ProfileScreen(session: env.session, profile: env.profile, api: env.api, developer: $developer, onLogin: login)
        #else
        return ProfileScreen(session: env.session, profile: env.profile, api: env.api, onLogin: login)
        #endif
    }

    private var tabs: some View {
        // 탭 막대를 TabView 의 safeAreaInset 으로 두면 안쪽 화면에 안전 영역이 전해지지 않아
        // 상세의 `평점 남기기`와 지도 시트 아래가 막대 뒤에 가려진다. 그래서 위아래로 쌓는다
        VStack(spacing: 0) {
            TabView(selection: $tab) {
                PublicListsScreen(lists: env.publicLists, likes: env.listLikes, recommend: env.recommend, session: env.session,
                                  api: env.api, bookmarks: env.bookmarks, myReviews: env.myReviews,
                                  onLogin: { showsLogin = true }, onReviewed: reviewed, onShowFolders: showFolders)
                                    .tag(Tab.lists).toolbar(.hidden, for: .tabBar)
                MapScreen(model: env.map, location: env.location, session: env.session, naver: env.naver, api: env.api,
                          bookmarks: env.bookmarks, myReviews: env.myReviews, onLogin: { showsLogin = true }, onReviewed: reviewed)
                                    .tag(Tab.map).toolbar(.hidden, for: .tabBar)
                RecordsScreen(bookmarks: env.bookmarks, folders: env.folders, myReviews: env.myReviews, session: env.session,
                              api: env.api, onLogin: { showsLogin = true }, onProfile: openProfile, onReviewed: reviewed,
                              onBrowse: { tab = .lists }, foldersRequest: foldersRequest,
                              segment: $recordsSegment)
                                    .tag(Tab.records).toolbar(.hidden, for: .tabBar)
            }
            CustomTabBar(items: Self.items, selectedID: tab.rawValue) { tab = Tab(rawValue: $0) ?? .lists }
        }
        .tint(DesignTokens.warmOrange)
        .sheet(isPresented: $showsProfile, onDismiss: {
            if loginAfterProfile {
                loginAfterProfile = false
                showsLogin = true
            }
        }) { profileSheet }
        .sheet(item: Binding(get: { env.folders.picking }, set: { if $0 == nil { env.folders.closePicker() } })) { _ in
            FolderPickerSheet(model: env.folders)
        }
        .fullScreenCover(isPresented: $showsLogin) {
            LoginScreen(session: env.session, showsApple: env.appleSignInEnabled, onBrowse: {
                showsLogin = false
                tab = .lists
            })
        }
    }
}

/// 세션 알림 한 줄 (계정 삭제). 2초 뒤 사라진다
private struct SessionNoticeToast: View {
    let session: SessionModel

    var body: some View {
        if let notice = session.notice {
            Text(notice)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
                .background(DesignTokens.onSurface.opacity(0.9), in: Capsule())
                .accessibilityIdentifier("session.notice")
                .transition(.opacity)
                .task(id: notice) {
                    do {
                        try await Task.sleep(for: .seconds(2))
                        session.clearNotice()
                    } catch {}
                }
        }
    }
}
