import Foundation

public enum APIError: Error, Equatable, Sendable {
    /// 401 GATEWAY_INVALID_TOKEN: 토큰을 지우고 다시 로그인
    case authExpired
    /// 401 PLACE_AUTH_REQUIRED: 로그인 화면으로
    case loginRequired
    /// 그 외 4xx (errorCode로 화면 문구를 고른다)
    case client(errorCode: String?, message: String)
    /// 5xx (Kong 기본 형식 `{"message"}` 포함)
    case upstream(message: String)
    /// 연결 실패·응답 해석 실패
    case network(String)
}

/// HTTP 오류 분류 (웹 lib.js `classifyError`). 본문이 봉투가 아니거나 비어도 깨지지 않는다.
public func classifyError(status: Int, data: Data) -> APIError {
    let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let result = root?["result"] as? [String: Any]
    let errorCode = result?["errorCode"] as? String
    let message = (result?["message"] as? String) ?? (root?["message"] as? String) ?? "HTTP \(status)"
    if status == 401 && errorCode == "GATEWAY_INVALID_TOKEN" { return .authExpired }
    if status == 401 && errorCode == "PLACE_AUTH_REQUIRED" { return .loginRequired }
    if status >= 500 { return .upstream(message: message) }
    return .client(errorCode: errorCode, message: message)
}
