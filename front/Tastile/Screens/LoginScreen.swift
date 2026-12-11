import SwiftUI
import TastileCore

/// 카카오 로그인, 이메일 로그인·가입. 이메일은 성공하면 닫히고, 카카오는 성공하면 지도로 돌아간다.
struct LoginScreen: View {
    let session: SessionModel
    /// 지도 탭으로 돌아간다 ("로그인 없이 지도 둘러보기", 카카오 로그인 성공)
    let onShowMap: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false

    var body: some View {
        VStack(spacing: DesignTokens.Space.lg) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left").foregroundStyle(DesignTokens.onSurface)
                        .frame(width: 40, height: 40).background(DesignTokens.surfaceLowest, in: Circle())
                }
                .accessibilityLabel("닫기")
                Spacer()
            }
            Spacer()
            header
            kakaoButton
            divider
            fields
            buttons
            Button("로그인 없이 지도 둘러보기", action: onShowMap)
                .font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.primary)
            Spacer()
        }
        .padding(DesignTokens.Space.lg)
        .background(DesignTokens.background.ignoresSafeArea())
        .onAppear { session.clearMessage() }
    }

    private var header: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Image(systemName: "mappin.circle.fill").font(.system(size: 44)).foregroundStyle(DesignTokens.warmOrange)
            Text("Tastile").font(.largeTitle.weight(.bold)).foregroundStyle(DesignTokens.onSurface)
            Text("로그인하고 내 리뷰와 취향을 관리해보세요").font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
        }
    }

    /// 카카오 디자인 가이드: 노란 배경(#FEE500), 85% 검정 글자
    private var kakaoButton: some View {
        Button {
            busy = true
            Task {
                let ok = await session.loginWithKakao()
                busy = false
                if ok { onShowMap() }
            }
        } label: {
            HStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: "message.fill")
                Text("카카오로 시작하기").font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Color.black.opacity(0.85))
            .background(Color(red: 0xFE / 255, green: 0xE5 / 255, blue: 0), in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
        }
        .disabled(busy)
        .accessibilityIdentifier("login.kakao")
    }

    private var divider: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Rectangle().fill(DesignTokens.outlineVariant).frame(height: 1)
            Text("또는 이메일로").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant).fixedSize()
            Rectangle().fill(DesignTokens.outlineVariant).frame(height: 1)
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
            Button { submit { await session.login(email: email, password: password) } } label: {
                Text("로그인").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
                    .background(enabled ? DesignTokens.warmOrange : DesignTokens.outlineVariant,
                                in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            }
            .accessibilityIdentifier("login.submit")
            Button { submit { await session.signUp(email: email, password: password) } } label: {
                Text("이메일로 가입하기").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(DesignTokens.onSurface)
                    .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card).stroke(DesignTokens.outlineVariant))
            }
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
            .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card).stroke(DesignTokens.outlineVariant))
    }
}
