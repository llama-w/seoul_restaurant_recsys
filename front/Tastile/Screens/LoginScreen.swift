import AuthenticationServices
import SwiftUI
import TastileCore

/// Apple 로그인(스위치가 켜져 있을 때 맨 위), 카카오 로그인(크게), 이메일 로그인·가입(`이메일로 계속하기`를 누르면 펼쳐진다).
/// 이메일은 성공하면 닫히고, 카카오는 성공하면 지도로 돌아간다. 처음이면 그 위에 온보딩이 나온다.
struct LoginScreen: View {
    let session: SessionModel
    /// Apple 로그인 버튼 (xcconfig `APPLE_SIGN_IN`)
    var showsApple = false
    /// 지도 탭으로 돌아간다 ("로그인 없이 둘러보기", 카카오 로그인 성공)
    let onBrowse: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    /// `이메일로 계속하기`를 누르면 입력 칸이 펼쳐진다
    @State private var showsEmail = false

    /// Assets.xcassets 의 로고 (앱 아이콘과 같은 그림). 화면은 🍽 로 그리지만 에셋 검사가 이 이름을 쓴다
    static let logoImageName = "Logo"

    var body: some View {
        // 닫기 버튼은 스크롤 밖 상단에 고정한다: 키보드가 올라와 내용이 화면보다 길어져도 상태 표시줄 아래에 남는다
        VStack(spacing: 0) {
            topBar
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: DesignTokens.Space.lg) {
                        header
                        if showsApple { appleButton }
                        kakaoButton
                        if showsApple, let message = session.message, !showsEmail {
                            Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                                .accessibilityIdentifier("login.message")
                        }
                        if showsEmail {
                            divider
                            fields
                            buttons
                        } else {
                            emailToggle
                        }
                        Button("로그인 없이 둘러보기", action: onBrowse)
                            .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.primary)
                    }
                    .padding(DesignTokens.Space.lg)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height) // 여유가 있으면 가운데
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .onAppear { session.clearMessage() }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left").foregroundStyle(DesignTokens.onSurface)
                    .frame(width: DesignTokens.Size.emojiBadge, height: DesignTokens.Size.emojiBadge)
                    .background(DesignTokens.surfaceLowest, in: Circle()).softShadow()
            }
            .accessibilityLabel("닫기")
            Spacer()
        }
        .padding(.horizontal, DesignTokens.Space.lg)
        .padding(.top, DesignTokens.Space.sm)
    }

    private var header: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Text("🍽").font(.system(size: DesignTokens.Size.heroEmoji)).accessibilityHidden(true)
            Text("Tastile").font(.rounded(.largeTitle)).foregroundStyle(DesignTokens.onSurface)
            Text("내 입맛에 맞는 맛집 지도").font(.rounded(.subheadline, weight: .semibold))
                .foregroundStyle(DesignTokens.onSurfaceVariant)
        }
    }

    /// 카카오 디자인 가이드: 카카오 노란색 그대로 (`KakaoButtonStyle`)
    private var kakaoButton: some View {
        Button {
            busy = true
            Task {
                let ok = await session.loginWithKakao()
                busy = false
                if ok { onBrowse() }
            }
        } label: {
            HStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: "message.fill")
                Text("카카오로 시작하기")
            }
        }
        .buttonStyle(KakaoButtonStyle())
        .disabled(busy)
        .accessibilityIdentifier("login.kakao")
    }

    /// Apple 디자인 지침: 기본 검은 버튼을 카카오 버튼과 같은 크기로, 그 위에 둔다
    private var appleButton: some View {
        AppleIDButton {
            busy = true
            Task {
                let ok = await session.loginWithApple()
                busy = false
                if ok { onBrowse() }
            }
        }
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.button, maxHeight: DesignTokens.Size.button)
        .disabled(busy)
        .accessibilityIdentifier("login.apple")
    }

    private var emailToggle: some View {
        Button("이메일로 계속하기") { withAnimation { showsEmail = true } }
            .buttonStyle(.secondaryAction)
            .accessibilityIdentifier("login.emailToggle")
    }

    private var divider: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Rectangle().fill(DesignTokens.outlineVariant).frame(height: DesignTokens.Size.hairline)
            Text("또는 이메일로").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant).fixedSize()
            Rectangle().fill(DesignTokens.outlineVariant).frame(height: DesignTokens.Size.hairline)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            TextField("이메일", text: $email)
                .textContentType(.username).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("login.email")
                .modifier(InputStyle())
            SecureField("비밀번호 (8자 이상)", text: $password)
                .textContentType(.password)
                .accessibilityIdentifier("login.password")
                .modifier(InputStyle())
            if let message = session.message {
                Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                    .accessibilityIdentifier("login.message")
            }
        }
    }

    private var buttons: some View {
        let enabled = !busy && SessionModel.canSubmit(email: email, password: password)
        return VStack(spacing: DesignTokens.Space.sm) {
            Button("로그인") { submit { await session.login(email: email, password: password) } }
                .buttonStyle(.primaryAction(enabled: enabled))
                .accessibilityIdentifier("login.submit")
            Button("이메일로 가입하기") { submit { await session.signUp(email: email, password: password) } }
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("login.signup")
        }
        .disabled(!enabled)
    }

    private func submit(_ action: @escaping () async -> Bool) {
        busy = true
        Task {
            let ok = await action()
            busy = false
            if ok { dismiss() }
        }
    }
}

private struct InputStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(DesignTokens.Space.md)
            .whiteCard()
    }
}

/// `ASAuthorizationAppleIDButton` (검은색, "Apple로 계속하기"). 누르면 `action`
private struct AppleIDButton: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(authorizationButtonType: .continue, authorizationButtonStyle: .black)
        button.cornerRadius = DesignTokens.Radius.button
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}
