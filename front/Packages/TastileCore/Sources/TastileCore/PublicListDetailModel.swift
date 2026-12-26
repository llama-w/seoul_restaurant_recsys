import Foundation
import Observation

/// 리스트 화면: 가게 목록과 신고. 좋아요는 `PublicLikesModel`.
@MainActor @Observable
public final class PublicListDetailModel {
    public enum State: Equatable, Sendable { case loading, loaded, notFound, failed }

    public static let reportedMessage = "신고했어요"
    public static let reportFailureMessage = "신고하지 못했어요"

    public let folderId: Int
    public private(set) var detail: PublicListDetail?
    public private(set) var state: State = .loading
    public private(set) var notice: String?
    public var onReported: @MainActor () -> Void = {}
    /// `detail`을 받아 온 로그인 상태 (`liked`·`mine`은 로그인마다 다르다)
    private var loadedRevision: Int?

    private let api: TastileAPI
    private let session: SessionModel
    private let likes: PublicLikesModel

    public init(folderId: Int, api: TastileAPI, session: SessionModel, likes: PublicLikesModel) {
        self.folderId = folderId
        self.api = api
        self.session = session
        self.likes = likes
    }

    public func load() async {
        let revision = session.revision
        if loadedRevision != revision {
            detail = nil
            state = .loading
        }
        let version = likes.version(folderId)
        do {
            let result = try await session.authorized { token in
                try await self.api.publicList(folderId: self.folderId, token: token)
            }
            guard revision == session.revision else { return }
            detail = result
            loadedRevision = revision
            state = .loaded
            likes.received(folderId: folderId, liked: result.liked, likeCount: result.likeCount, since: version)
        } catch is CancellationError {
            return
        } catch APIError.client(let code, _) where code == "PLACE_LIST_NOT_FOUND" {
            guard revision == session.revision else { return }
            detail = nil
            state = .notFound
        } catch {
            guard revision == session.revision else { return }
            if detail == nil { state = .failed }
        }
    }

    public func report() async -> PublicLikesModel.Outcome? {
        guard session.accessToken != nil else { return .loginRequired }
        notice = nil
        do {
            try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                try await self.api.reportList(folderId: self.folderId, token: token)
            }
            notice = Self.reportedMessage
            onReported()
            return .done
        } catch APIError.loginRequired, APIError.authExpired {
            return .loginRequired
        } catch {
            notice = Self.reportFailureMessage
            return nil
        }
    }
}
