import Testing
import Foundation
@testable import TastileCore

/// URLProtocol 스텁 (네트워크 없음). 전역 핸들러를 쓰므로 스위트는 직렬 실행.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, headers, data) = Self.handler!(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct APIClientTests {
    func makeClient() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return APIClient(baseURL: URL(string: "http://localhost:9000")!, session: URLSession(configuration: config))
    }

    @Test func loginReturnsTokensAndKeepsRequestId() async throws {
        StubURLProtocol.handler = { _ in
            (200, ["X-Request-Id": "req-123"],
             Data(#"{"code":200,"result":{"accessToken":"a","refreshToken":"r","tokenType":"Bearer","expiresIn":900}}"#.utf8))
        }
        let client = makeClient()
        let tokens = try await client.login(email: "a@b.com", password: "pw123456")
        #expect(tokens == TokenPair(accessToken: "a", refreshToken: "r"))
        #expect(await client.lastRequestId == "req-123")
    }

    @Test func recommendDecodesResult() async throws {
        StubURLProtocol.handler = { _ in
            (200, [:], Data(#"{"code":200,"result":{"strategy":"popularity","items":[{"id":1,"name":"a","category":"CAFE","lat":37.5,"lng":127.0,"reviewCount":0,"ratingAvg":null}]}}"#.utf8))
        }
        let r = try await makeClient().recommend(bounds: Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57), category: nil, token: nil)
        #expect(r.strategy == .popularity)
        #expect(r.items.first?.rank == 1)
    }

    @Test func errorStatusIsClassified() async throws {
        StubURLProtocol.handler = { _ in
            (401, ["X-Request-Id": "req-9"], Data(#"{"code":401,"result":{"errorCode":"GATEWAY_INVALID_TOKEN","message":"x"}}"#.utf8))
        }
        let client = makeClient()
        await #expect(throws: APIError.authExpired) {
            try await client.recommend(bounds: Bounds(west: 126.97, south: 37.56, east: 126.99, north: 37.57), category: nil, token: "t")
        }
        #expect(await client.lastRequestId == "req-9")
    }

    @Test func signupAndReviewSucceedOn201() async throws {
        StubURLProtocol.handler = { _ in (201, [:], Data(#"{"code":201,"result":{"id":1}}"#.utf8)) }
        let client = makeClient()
        try await client.signup(email: "a@b.com", password: "pw123456")
        try await client.createReview(placeId: 1, draft: try ReviewDraft.validate(rating: 5, content: nil), token: "t")
    }

    @Test func undecodableSuccessBodyIsNetworkError() async {
        StubURLProtocol.handler = { _ in (200, [:], Data("not json".utf8)) }
        let client = makeClient()
        await #expect(throws: APIError.self) {
            try await client.login(email: "a@b.com", password: "pw123456")
        }
    }
}
