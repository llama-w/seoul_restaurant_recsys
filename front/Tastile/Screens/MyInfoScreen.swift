import SwiftUI
import TastileCore
#if DEBUG
import UIKit
#endif

/// 내 정보: 맨 위 프로필 카드(닉네임, 로그인 상태 한 줄, 바꾸기), 아래 카드들(내가 남긴 리뷰, 음식 취향 바꾸기, 로그아웃).
/// 디버그 빌드에서만 맨 아래 버전 줄을 7번 누르면 "개발자" 영역이 나타난다 (앱을 다시 켜면 숨는다).
struct MyInfoScreen: View {
    let session: SessionModel
    let profile: ProfileModel
    let myReviews: MyReviewsModel
    let bookmarks: BookmarkModel
    let map: MapModel
    let naver: NaverAuth
    let api: APIClient
    let onLogin: () -> Void
    /// `지도에서 찾아보기`: 지도 탭으로 옮긴다
    let onShowMap: () -> Void

    enum Route: Hashable {
        case reviews
        case detail(PlaceSummary)
        case review(PlaceSummary)
    }

    @State private var path: [Route] = []
    @State private var editingNickname = false
    @State private var nicknameDraft = ""
    #if DEBUG
    /// `-ShowDeveloperSection YES` 실행 인자로 처음부터 보이게 할 수 있다 (UI 테스트)
    @State private var developer = DeveloperUnlock(forced: UserDefaults.standard.bool(forKey: "ShowDeveloperSection"))
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: DesignTokens.Space.sm) {
                    profileCard
                    if session.isLoggedIn { reviewsRow; tasteRow; logoutRow }
                    #if DEBUG
                    if developer.isUnlocked { DeveloperSection(session: session, api: api) }
                    versionLine
                    #endif
                }
                .padding(DesignTokens.Space.md)
            }
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle("내 정보")
            .task(id: session.revision) { await profile.load() }
            .task(id: session.revision) { await myReviews.load() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .reviews:
                    MyReviewsScreen(model: myReviews, onOpen: { path.append(.detail($0)) }, onShowMap: {
                        path = []
                        onShowMap()
                    })
                case .detail(let place):
                    PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin) {
                        if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
                    }
                case .review(let place):
                    ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                         onReviewed: { [map] in map.reviewed() })) { outcome in
                        switch outcome {
                        case .reviewed: path = [.reviews]
                        case .loginRequired: onLogin()
                        }
                    }
                }
            }
            .alert("닉네임 바꾸기", isPresented: $editingNickname) {
                TextField("2~12자", text: $nicknameDraft)
                    .accessibilityIdentifier("myinfo.nicknameField")
                Button("저장") { Task { _ = await profile.saveNickname(nicknameDraft) } }
                Button("취소", role: .cancel) {}
            } message: {
                Text("실명이나 연락처는 쓰지 마세요")
            }
        }
    }

    /// 맨 위 카드: 복숭아 원 안 🙂, 닉네임, 상태 한 줄, `바꾸기`
    private var profileCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(spacing: DesignTokens.Space.md) {
                Text("🙂").font(.title2)
                    .frame(width: DesignTokens.Size.button, height: DesignTokens.Size.button)
                    .background(DesignTokens.primaryContainerSoft, in: Circle())
                    .accessibilityHidden(true)
                if session.isLoggedIn {
                    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                        Text(profile.nickname ?? "-").font(.rounded(.title3)).foregroundStyle(DesignTokens.onSurface)
                            .accessibilityIdentifier("myinfo.nickname")
                        Text(session.displayName ?? SessionModel.pastedTokenName)
                            .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                            .accessibilityIdentifier("myinfo.name")
                    }
                    Spacer(minLength: 0)
                    Button("바꾸기") {
                        nicknameDraft = profile.nickname ?? ""
                        editingNickname = true
                    }
                    .font(.rounded(.footnote)).foregroundStyle(DesignTokens.warmOrange)
                    .padding(.horizontal, DesignTokens.Space.md).frame(height: DesignTokens.Size.categoryPill)
                    .background(DesignTokens.primaryContainerSoft, in: Capsule())
                    .buttonStyle(.pressable)
                    .disabled(profile.nickname == nil)
                    .accessibilityIdentifier("myinfo.editNickname")
                } else {
                    Text("로그인하지 않았어요").font(.rounded(.body)).foregroundStyle(DesignTokens.onSurfaceVariant)
                    Spacer(minLength: 0)
                }
            }
            if !session.isLoggedIn {
                Button("로그인", action: onLogin)
                    .buttonStyle(.primaryAction)
                    .accessibilityIdentifier("myinfo.login")
            }
            if let message = profile.nicknameMessage {
                Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                    .accessibilityIdentifier("myinfo.nicknameMessage")
            }
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whiteCard()
    }

    private var reviewsRow: some View {
        NavigationLink(value: Route.reviews) {
            row("내가 남긴 리뷰", trailing: "\(myReviews.cards.count)")
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("myinfo.reviews")
    }

    private var tasteRow: some View {
        NavigationLink { TasteEditScreen(model: profile) } label: { row("음식 취향 바꾸기", trailing: nil) }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("myinfo.taste")
    }

    private func row(_ title: String, trailing: String?) -> some View {
        HStack {
            Text(title).font(.rounded(.body, weight: .semibold)).foregroundStyle(DesignTokens.onSurface)
            Spacer()
            if let trailing { Text(trailing).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurfaceVariant) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
        .whiteCard()
        .contentShape(Rectangle())
    }

    private var logoutRow: some View {
        Button { session.logout() } label: {
            Text("로그아웃").font(.rounded(.body, weight: .semibold)).foregroundStyle(DesignTokens.error)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
                .whiteCard()
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("myinfo.logout")
    }

    #if DEBUG
    /// 앱 버전 줄. 7번 누르면 `개발자` 영역이 나타난다.
    private var versionLine: some View {
        Button { developer.tap() } label: {
            Text(Self.versionText).font(.caption).foregroundStyle(DesignTokens.onSurfaceVariant)
                .padding(DesignTokens.Space.md)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("myinfo.version")
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Tastile \(version) (\(build))"
    }
    #endif
}

#if DEBUG
/// 개발 토큰 붙여넣기(`issue_dev_token`), 마지막 `X-Request-Id` 복사.
private struct DeveloperSection: View {
    let session: SessionModel
    let api: APIClient
    @State private var token = ""
    @State private var requestId: String?
    @FocusState private var tokenFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text("개발자").font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("myinfo.developer")
            TextField("개발 토큰 붙여넣기", text: $token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced))
                .focused($tokenFocused)
                .accessibilityIdentifier("dev.token")
            Button("토큰 저장") {
                session.pasteDevToken(token)
                token = ""
                tokenFocused = false // 키보드가 탭 바를 가리지 않게
            }
            .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("dev.saveToken")
            HStack {
                VStack(alignment: .leading) {
                    Text("마지막 X-Request-Id").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    Text(requestId ?? "없음").font(.system(.footnote, design: .monospaced)).lineLimit(1)
                        .accessibilityIdentifier("dev.requestId")
                }
                Spacer()
                Button("복사") { UIPasteboard.general.string = requestId }
                    .disabled(requestId == nil)
            }
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whiteCard()
        .task(id: session.revision) { requestId = await api.lastRequestId }
    }
}
#endif
