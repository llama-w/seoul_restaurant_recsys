import Foundation
import Observation

/// 리뷰 쓰기 상태. 별점(필수) + 선택 버튼 + 선택 본문을 서버 규칙(`ReviewDraft.validate`)으로 검증해 보낸다.
/// 별점이 5점에 쏠리지 않게 3점에서 시작하고, 5점은 보내기 전에 한 번 묻는다 (front-map-dots.md "별점 기본 3점").
@MainActor @Observable
public final class ReviewModel {
    /// 화면이 할 일: 등록됨(상세를 닫고 지도로), 로그인 필요(로그인 화면으로)
    public enum Outcome: Equatable, Sendable { case reviewed, loginRequired }

    public let place: PlaceSummary
    public var rating: Int? = 3
    public var content = ""
    /// 고른 선택 버튼 (처음에는 아무것도 없다, place-review-tags.md)
    public private(set) var tags: Set<ReviewTag> = []
    /// 등록 버튼 아래 고정 한국어 문구
    public private(set) var message: String?
    public private(set) var isSubmitting = false
    /// 5점 등록 전 확인 창 ("나의 소울 음식점인가요?")
    public private(set) var asksFiveStars = false
    /// 201 뒤 "지도 새로고침" 신호
    public var onReviewed: @MainActor () -> Void
    /// 간 날짜 (서울 날짜로 보낸다). 새로 쓰면 오늘
    public var visitedOn: Date
    /// 고르는 범위: 2000-01-01 ~ 오늘 (서버 규칙과 같다)
    public let dateRange: ClosedRange<Date>
    /// 고치는 일기 (nil이면 새로 쓴다)
    public let editing: MyReviewItem?

    private let api: TastileAPI
    private let session: SessionModel

    public init(place: PlaceSummary, api: TastileAPI, session: SessionModel, editing: MyReviewItem? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                onReviewed: @escaping @MainActor () -> Void) {
        self.place = place
        self.api = api
        self.session = session
        self.onReviewed = onReviewed
        self.editing = editing
        let today = DiaryRules.day(from: DiaryRules.dayString(now()))!
        dateRange = DiaryRules.day(from: DiaryRules.firstDay)!...today
        visitedOn = editing?.visitedOn.flatMap(DiaryRules.day(from:)) ?? today
        if let editing {
            rating = editing.rating
            content = editing.content ?? ""
            tags = Set(editing.tags.compactMap(ReviewTag.init(rawValue:)))
        }
    }

    public static let notice = "일기는 나만 봐요. 별점은 이름 없이 가게 평균에 들어가요"
    public static let placeholder = "오늘 이 집 어땠나요?"
    public var submitTitle: String { editing == nil ? "일기 저장" : "고친 내용 저장" }

    public var isOverLimit: Bool { ReviewDraft.codePointCount(content) > ReviewDraft.maxContentLength }

    /// `n / 1000` (앞뒤 공백 제거 후 코드 포인트 수, 서버와 같음)
    public var countText: String { "\(ReviewDraft.codePointCount(content)) / \(ReviewDraft.maxContentLength)" }

    public var canSubmit: Bool { rating != nil && !isOverLimit && !isSubmitting }

    public static let ratingTitle = "음식은 어땠나요?"
    public static let ratingHint = "별점에 따라 내 추천이 달라져요"
    public static let tagsTitle = "해당하는 것만 골라 주세요 (선택)"
    public static let fiveStarTitle = "나의 소울 음식점인가요?"
    public static let fiveStarMessage = "5점은 정말 아끼는 곳에만 남겨 주세요"
    public static let fiveStarConfirm = "네, 소울 음식점이에요"
    public static let fiveStarCancel = "다시 고를게요"

    public nonisolated static func caption(for rating: Int?) -> String {
        switch rating {
        case 1?: "1점 · 두 번은 안 갈 듯"
        case 2?: "2점 · 조금 아쉬워요"
        case 3?: "3점 · 보통이에요"
        case 4?: "4점 · 또 가고 싶어요"
        case 5?: "5점 · 나의 소울 음식점"
        default: "별을 눌러 평점을 골라 주세요"
        }
    }

    /// 별 아래 캡션 앞 표정 그림 문자. 1~5 밖은 없음.
    public nonisolated static func emoji(for rating: Int?) -> String? {
        switch rating {
        case 1?: "😣"
        case 2?: "😕"
        case 3?: "🙂"
        case 4?: "😋"
        case 5?: "🥰"
        default: nil
        }
    }

    /// 고른 별점이 추천에 하는 일 (place 의 취향 점수와 맞춘다)
    public static func guide(for rating: Int?) -> String? {
        switch rating {
        case 1?: "이 가게는 추천하지 않고, 비슷한 가게는 덜 보여 드려요"
        case 2?: "비슷한 가게를 덜 보여 드려요"
        case 3?: "추천은 그대로예요. 비슷한 가게를 더 보고 싶다면 4점 이상을 주세요"
        case 4?: "비슷한 가게를 더 보여 드려요"
        case 5?: "비슷한 가게를 더 많이 보여 드려요"
        default: nil
        }
    }

    /// 버튼을 누르면 고르고, 다시 누르면 푼다
    public func toggle(_ tag: ReviewTag) {
        if tags.contains(tag) { tags.remove(tag) } else { tags.insert(tag) }
    }

    /// 등록 버튼. 5점이면 보내지 않고 확인 창을 띄운다 (`confirmFiveStars` / `keepEditing`).
    public func submit() async -> Outcome? {
        guard !isSubmitting, !asksFiveStars else { return nil }
        if rating == 5 {
            asksFiveStars = true
            return nil
        }
        return await send()
    }

    /// 확인 창의 `네, 소울 음식점이에요`. 확인 창이 떠 있을 때 한 번만 보낸다.
    public func confirmFiveStars() async -> Outcome? {
        guard asksFiveStars else { return nil }
        asksFiveStars = false
        return await send()
    }

    /// 확인 창의 `다시 고를게요`: 화면에 남고 별점·본문은 그대로다.
    public func keepEditing() { asksFiveStars = false }

    /// 보내고 결과를 돌려준다. 실패는 `message`에 남기고 nil.
    private func send() async -> Outcome? {
        guard !isSubmitting else { return nil }
        message = nil
        let draft: ReviewDraft
        do {
            draft = try ReviewDraft.validate(rating: rating, content: content, tags: tags,
                                             visitedOn: DiaryRules.dayString(visitedOn))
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
                if let editing {
                    let patch = Self.patch(from: editing, to: draft)
                    if !patch.isEmpty { try await api.updateReview(reviewId: editing.reviewId, patch: patch, token: token) }
                } else {
                    try await api.createReview(placeId: place.id, draft: draft, token: token)
                }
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

    /// 저장된 일기와 다른 필드만 담는다. 한 줄 평가를 비우면 `content: null`
    static func patch(from saved: MyReviewItem, to draft: ReviewDraft) -> DiaryPatch {
        var patch = DiaryPatch()
        if draft.rating != saved.rating { patch.rating = draft.rating }
        if draft.content != saved.content { patch.content = .some(draft.content) }
        let savedTags = ReviewTag.ordered(Set(saved.tags.compactMap(ReviewTag.init(rawValue:))))
        if draft.tags != savedTags { patch.tags = draft.tags }
        if draft.visitedOn != saved.visitedOn { patch.visitedOn = draft.visitedOn }
        return patch
    }

    private static func message(for error: Error) -> String {
        guard case .client(let code, _)? = error as? APIError else { return "잠시 후 다시 시도해 주세요" }
        switch code {
        case "PLACE_REVIEW_NOT_FOUND": return "지워졌거나 없는 일기예요"
        case "PLACE_RESTAURANT_NOT_FOUND": return "문을 닫았거나 없는 가게예요"
        case "PLACE_INVALID_REVIEW": return "평점과 내용을 확인해 주세요"
        default: return "잠시 후 다시 시도해 주세요"
        }
    }
}
