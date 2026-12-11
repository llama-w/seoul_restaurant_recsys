import SwiftUI
import TastileCore
#if DEBUG
import UIKit
#endif

/// 내 정보: 로그인 상태(이메일, "카카오 계정으로 로그인됨" 또는 "붙여넣은 토큰"), 로그아웃. 디버그 빌드에서만 "개발자" 영역.
struct MyInfoScreen: View {
    let session: SessionModel
    let api: APIClient
    let onLogin: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section { account }
                #if DEBUG
                DeveloperSection(session: session, api: api)
                #endif
            }
            .navigationTitle("내 정보")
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
