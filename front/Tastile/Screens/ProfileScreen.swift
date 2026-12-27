import SwiftUI
import TastileCore
#if DEBUG
import UIKit
#endif

/// 프로필 (내 기록 오른쪽 위 동그라미 → 시트): 맨 위 프로필 카드(닉네임, 로그인 상태 한 줄, 바꾸기),
/// 아래 카드들(음식 취향 바꾸기, 로그아웃), 맨 아래 `계정 삭제`(auth-apple-login.md).
/// 디버그 빌드에서만 맨 아래 버전 줄을 7번 누르면 "개발자" 영역이 나타난다 (앱을 다시 켜면 숨는다).
struct ProfileScreen: View {
    let session: SessionModel
    let profile: ProfileModel
    let api: APIClient
    #if DEBUG
    /// 시트를 닫았다 열어도 남도록 탭 화면이 들고 있다
    @Binding var developer: DeveloperUnlock
    #endif
    let onLogin: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editingNickname = false
    @State private var nicknameDraft = ""
    @State private var confirmsDeletion = false
    @State private var deleting = false
    @State private var deletionFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Space.sm) {
                    profileCard
                    if session.isLoggedIn { tasteRow; logoutRow }
                    NavigationLink { LicensesScreen() } label: { row("오픈소스 고지") }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("profile.licenses")
                    #if DEBUG
                    if developer.isUnlocked { DeveloperSection(session: session, api: api) }
                    versionLine
                    #endif
                    if session.isLoggedIn { deleteAccountRow }
                }
                .padding(DesignTokens.Space.md)
            }
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle("프로필")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                        .tint(DesignTokens.primary)
                        .accessibilityIdentifier("profile.close")
                }
            }
            .task(id: session.revision) { await profile.load() }
            .alert("닉네임 바꾸기", isPresented: $editingNickname) {
                TextField("2~12자", text: $nicknameDraft)
                    .accessibilityIdentifier("myinfo.nicknameField")
                Button("저장") { Task { _ = await profile.saveNickname(nicknameDraft) } }
                Button("취소", role: .cancel) {}
            } message: {
                Text("실명이나 연락처는 쓰지 마세요")
            }
            .alert("계정 삭제", isPresented: $confirmsDeletion) {
                Button("삭제", role: .destructive) { deleteAccount() }
                Button("취소", role: .cancel) {}
            } message: {
                Text("계정을 삭제하면 일기, 맛집 리스트, 즐겨찾기가 모두 지워지고 되돌릴 수 없어요.")
            }
            .alert(SessionModel.deletionFailedMessage, isPresented: $deletionFailed) {
                Button("확인", role: .cancel) {}
            }
        }
        // 로그아웃하면 닫는다 (로그인 전의 동그라미는 로그인 화면을 연다)
        .onChange(of: session.isLoggedIn) { _, loggedIn in
            if !loggedIn { dismiss() }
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

    private var tasteRow: some View {
        NavigationLink { TasteEditScreen(model: profile) } label: { row("음식 취향 바꾸기") }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("myinfo.taste")
    }

    private func row(_ title: String) -> some View {
        HStack {
            Text(title).font(.rounded(.body, weight: .semibold)).foregroundStyle(DesignTokens.onSurface)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
        }
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
        .whiteCard()
        .contentShape(Rectangle())
    }

    /// 맨 아래 빨간 글씨. 로그인 방식과 상관없이 보인다 (Apple 유저는 지울 때 Apple 창이 한 번 더 뜬다)
    private var deleteAccountRow: some View {
        Button { confirmsDeletion = true } label: {
            Text("계정 삭제").font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.error)
                .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(deleting)
        .accessibilityIdentifier("myinfo.deleteAccount")
    }

    private func deleteAccount() {
        deleting = true
        Task {
            let result = await session.deleteAccount()
            deleting = false
            if result == .failed { deletionFailed = true } // 성공하면 로그아웃되어 시트가 닫힌다
        }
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
