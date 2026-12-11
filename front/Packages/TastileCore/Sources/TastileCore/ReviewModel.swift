import Foundation
import Observation

/// 리뷰 쓰기 상태. 별점(필수) + 선택 본문을 서버 규칙(`ReviewDraft.validate`)으로 검증해 보낸다.
@MainActor @Observable
public final class ReviewModel {
    /// 화면이 할 일: 등록됨(상세를 닫고 지도로), 로그인 필요(로그인 화면으로)
    public enum Outcome: Equatable, Sendable { case reviewed, loginRequired }

    public let place: PlaceSummary
    /// 기본 선택 없음
    public var rating: Int?
    public var content = ""
    /// 등록 버튼 아래 고정 한국어 문구
    public private(set) var message: String?
    public private(set) var isSubmitting = false
    /// 201 뒤 "지도 새로고침" 신호
    public var onReviewed: @MainActor () -> Void

    private let api: TastileAPI
    private let session: SessionModel

    public init(place: PlaceSummary, api: TastileAPI, session: SessionModel,
                onReviewed: @escaping @MainActor () -> Void) {
        self.place = place
        self.api = api
        self.session = session
        self.onReviewed = onReviewed
    }

    public var isOverLimit: Bool { ReviewDraft.codePointCount(content) > ReviewDraft.maxContentLength }

    /// `n / 1000` (앞뒤 공백 제거 후 코드 포인트 수, 서버와 같음)
    public var countText: String { "\(ReviewDraft.codePointCount(content)) / \(ReviewDraft.maxContentLength)" }

    public var canSubmit: Bool { rating != nil && !isOverLimit && !isSubmitting }

    public static func caption(for rating: Int?) -> String {
        switch rating {
        case 1?: "1점 · 아쉬웠어요"
        case 2?: "2점 · 조금 부족해요"
        case 3?: "3점 · 괜찮았어요"
        case 4?: "4점 · 맛있어요!"
        case 5?: "5점 · 최고예요!"
        default: "별을 눌러 평점을 골라 주세요"
        }
    }

    /// 보내고 결과를 돌려준다. 실패는 `message`에 남기고 nil.
    public func submit() async -> Outcome? {
        guard !isSubmitting else { return nil }
        message = nil
        let draft: ReviewDraft
        do {
            draft = try ReviewDraft.validate(rating: rating, content: content)
        } catch {
            message = "평점과 내용을 확인해 주세요"
            return nil
        }
        guard session.accessToken != nil else { return .loginRequired }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            // 만료면 세션이 한 번 갱신해 다시 보낸다 (401 은 처리 전에 거절된 것이라 중복 등록되지 않는다)
            try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                try await api.createReview(placeId: place.id, draft: draft, token: token)
            }
            onReviewed()
            return .reviewed
        } catch APIError.loginRequired {
            return .loginRequired
        } catch APIError.authExpired {
            return .loginRequired
        } catch {
            message = Self.message(for: error)
            return nil
        }
    }

    private static func message(for error: Error) -> String {
        guard case .client(let code, _)? = error as? APIError else { return "잠시 후 다시 시도해 주세요" }
        switch code {
        case "PLACE_REVIEW_DUPLICATE": return "이미 리뷰를 남긴 곳이에요"
        case "PLACE_RESTAURANT_NOT_FOUND": return "문을 닫았거나 없는 가게예요"
        case "PLACE_INVALID_REVIEW": return "평점과 내용을 확인해 주세요"
        default: return "잠시 후 다시 시도해 주세요"
        }
    }
}
