import Testing
import Foundation
@testable import TastileCore

struct ClassifyErrorTests {
    private func envelope(_ code: Int, _ errorCode: String, _ message: String = "m") -> Data {
        Data("""
        {"code":\(code),"result":{"errorCode":"\(errorCode)","message":"\(message)"}}
        """.utf8)
    }

    @Test func gatewayInvalidTokenIsAuthExpired() {
        #expect(classifyError(status: 401, data: envelope(401, "GATEWAY_INVALID_TOKEN")) == .authExpired)
    }

    @Test func invalidCredentialsIsClientNotLogout() {
        let e = classifyError(status: 401, data: envelope(401, "AUTH_INVALID_CREDENTIALS"))
        guard case .client(let code, _) = e else { Issue.record("not client: \(e)"); return }
        #expect(code == "AUTH_INVALID_CREDENTIALS")
    }

    @Test func placeAuthRequiredIsLoginRequired() {
        #expect(classifyError(status: 401, data: envelope(401, "PLACE_AUTH_REQUIRED")) == .loginRequired)
    }

    @Test func kongDefaultBodyIsUpstreamKeepingMessage() {
        let data = Data(#"{"message":"An invalid response was received from the upstream server"}"#.utf8)
        #expect(classifyError(status: 502, data: data) == .upstream(message: "An invalid response was received from the upstream server"))
    }

    @Test func emptyOrNonJsonBodyIsUpstreamWithHttpStatus() {
        #expect(classifyError(status: 500, data: Data()) == .upstream(message: "HTTP 500"))
        #expect(classifyError(status: 500, data: Data("<html>".utf8)) == .upstream(message: "HTTP 500"))
    }

    @Test func otherClientErrorsKeepErrorCode() {
        let e = classifyError(status: 409, data: envelope(409, "PLACE_REVIEW_DUPLICATE", "dup"))
        #expect(e == .client(errorCode: "PLACE_REVIEW_DUPLICATE", message: "dup"))
    }
}
