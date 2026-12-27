import AuthenticationServices
import TastileCore
import UIKit

/// Apple 로그인 창 (AuthenticationServices). 이름·이메일은 요청하지 않는다 (auth-apple-login.md 결정 2).
/// 사용자가 닫으면 nil
@MainActor
final class AppleSignInProvider: NSObject, AppleCredentialProvider {
    private var continuation: CheckedContinuation<AppleCredential?, Error>?
    private var controller: ASAuthorizationController?

    func signIn(nonceHash: String) async throws -> AppleCredential? {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = []
        request.nonce = nonceHash
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<AppleCredential?, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }
}

extension AppleSignInProvider: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        let token = credential?.identityToken.flatMap { String(data: $0, encoding: .utf8) }
        let code = credential?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        Task { @MainActor in
            guard let token, let code else { return self.finish(.failure(AppleSignInFailed())) }
            self.finish(.success(AppleCredential(identityToken: token, authorizationCode: code)))
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        Task { @MainActor in self.finish(cancelled ? .success(nil) : .failure(error)) }
    }
}

extension AppleSignInProvider: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}

struct AppleSignInFailed: Error {}

#if DEBUG
/// UI 테스트용 가짜 Apple 창 (`TASTILE_UITEST_APPLE` = ok · cancel)
struct UITestAppleProvider: AppleCredentialProvider {
    let mode: String

    func signIn(nonceHash: String) async throws -> AppleCredential? {
        mode == "cancel" ? nil
            : AppleCredential(identityToken: "uitest-identity-token", authorizationCode: "uitest-authorization-code")
    }
}
#endif
