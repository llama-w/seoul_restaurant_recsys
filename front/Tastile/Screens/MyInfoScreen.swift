import SwiftUI
import TastileCore
#if DEBUG
import UIKit
#endif

/// 내 정보: 로그인 상태(이메일, "카카오 계정으로 로그인됨" 또는 "붙여넣은 토큰"), 로그아웃,
/// 닉네임과 "음식 취향 바꾸기"(user-onboarding.md). 디버그 빌드에서만 "개발자" 영역.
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

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section { account }
                if session.isLoggedIn { reviewsSection; tasteSection }
                #if DEBUG
                DeveloperSection(session: session, api: api)
                #endif
            }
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

    private var reviewsSection: some View {
        Section {
            NavigationLink(value: Route.reviews) {
                HStack {
                    Text("내가 남긴 리뷰").foregroundStyle(DesignTokens.onSurface)
                    Spacer()
                    Text("\(myReviews.cards.count)").foregroundStyle(DesignTokens.onSurfaceVariant)
                }
            }
            .accessibilityIdentifier("myinfo.reviews")
        }
    }

    @ViewBuilder
    private var tasteSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    Text("닉네임").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    Text(profile.nickname ?? "-").foregroundStyle(DesignTokens.onSurface)
                        .accessibilityIdentifier("myinfo.nickname")
                }
                Spacer()
                Button("바꾸기") {
                    nicknameDraft = profile.nickname ?? ""
                    editingNickname = true
                }
                .buttonStyle(.bordered).tint(DesignTokens.primary)
                .disabled(profile.nickname == nil)
                .accessibilityIdentifier("myinfo.editNickname")
            }
            if let message = profile.nicknameMessage {
                Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                    .accessibilityIdentifier("myinfo.nicknameMessage")
            }
            NavigationLink("음식 취향 바꾸기") { TasteEditScreen(model: profile) }
                .accessibilityIdentifier("myinfo.taste")
        } footer: {
            Text("닉네임은 내 정보에만 보여요")
        }
    }

    @ViewBuilder
    private var account: some View {
        if session.isLoggedIn {
            HStack {
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    Text(session.displayName ?? SessionModel.pastedTokenName)
                        .font(.headline).foregroundStyle(DesignTokens.onSurface)
                        .accessibilityIdentifier("myinfo.name")
                    if !session.isKakao { // 카카오는 이름 자리에 이미 "로그인됨"이 있다
                        Text("로그인됨").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    }
                }
                Spacer()
                Button("로그아웃") { session.logout() }
                    .buttonStyle(.bordered).tint(DesignTokens.primary)
                    .accessibilityIdentifier("myinfo.logout")
            }
        } else {
            HStack {
                Text("로그인하지 않았어요").foregroundStyle(DesignTokens.onSurfaceVariant)
                Spacer()
                Button("로그인", action: onLogin)
                    .buttonStyle(.borderedProminent).tint(DesignTokens.warmOrange)
                    .accessibilityIdentifier("myinfo.login")
            }
        }
    }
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
        Section("개발자") {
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
        .task(id: session.revision) { requestId = await api.lastRequestId }
    }
}
#endif
