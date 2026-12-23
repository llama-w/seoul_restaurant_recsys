import Foundation
import Observation

/// 리스트 좋아요. 화면을 나갔다 와도 요청이 이어지도록 앱에 하나만 둔다.
/// - 누르면 바로 바꿔 보이고, 실패하면 서버에 마지막으로 반영된 상태로 되돌린다
/// - 리스트마다 요청은 하나씩만 보내고, 끝날 때마다 마지막으로 누른 상태와 다르면 다시 보낸다
/// - 로그인이 바뀌면 잊는다
@MainActor @Observable
public final class PublicLikesModel {
    public enum Outcome: Equatable, Sendable { case done, loginRequired }

    public static let failureMessage = "좋아요를 저장하지 못했어요"

    public private(set) var message: String?
    /// 서버에 반영된 좋아요 수를 목록에 알린다
    public var onChanged: @MainActor (Int, Int) -> Void = { _, _ in }

    private var shown: [Int: ListLikeState] = [:]
    private var confirmed: [Int: ListLikeState] = [:]
    /// 누르거나 요청이 끝날 때마다 오른다: 그보다 먼저 보낸 조회의 응답은 버린다
    private var versions: [Int: Int] = [:]
    /// 요청을 보내는 중인 리스트 → 보낸 때의 로그인 상태
    private var syncing: [Int: Int] = [:]
    private var revision: Int

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel) {
        self.api = api
        self.session = session
        revision = session.revision
    }

    public func state(_ folderId: Int) -> ListLikeState? {
        revision == session.revision ? shown[folderId] : nil
    }

    /// 보내는 중일 때만: 목록 카드가 서버 응답을 기다리지 않고 보인다
    public func pendingCount(_ folderId: Int) -> Int? {
        syncing[folderId] == session.revision ? state(folderId)?.likeCount : nil
    }

    /// 조회를 보내기 전에 잡아 두고 `received`에 넘긴다
    public func version(_ folderId: Int) -> Int { versions[folderId, default: 0] }

    /// 상세를 받았을 때
    public func received(folderId: Int, liked: Bool, likeCount: Int, since: Int) {
        forgetOtherLogin()
        guard syncing[folderId] != revision, since == version(folderId) else { return }
        let state = ListLikeState(folderId: folderId, liked: liked, likeCount: likeCount)
        shown[folderId] = state
        confirmed[folderId] = state
    }

    /// 비로그인이면 아무것도 바꾸지 않고 `.loginRequired`. 실패는 `message`를 남기고 nil
    public func toggle(folderId: Int) async -> Outcome? {
        guard session.accessToken != nil else { return .loginRequired }
        forgetOtherLogin()
        guard let current = shown[folderId], let server = confirmed[folderId] else { return nil }
        message = nil
        shown[folderId] = Self.state(server, liked: !current.liked)
        versions[folderId, default: 0] += 1
        guard syncing[folderId] != revision else { return .done }
        return await sync(folderId)
    }

    public func dismissMessage() { message = nil }

    private func sync(_ folderId: Int) async -> Outcome? {
        let started = revision
        syncing[folderId] = started
        defer {
            if syncing[folderId] == started { syncing[folderId] = nil }
            // 로그인이 바뀌었으면 새 로그인이 보낸 조회를 버리지 않는다
            if started == session.revision { versions[folderId, default: 0] += 1 }
        }
        while let target = shown[folderId]?.liked, target != confirmed[folderId]?.liked {
            do {
                let result = try await session.authorized { token in
                    guard let token else { throw APIError.loginRequired }
                    return try await self.api.setListLike(folderId: folderId, liked: target, token: token)
                }
                guard started == session.revision else { return nil }
                confirmed[folderId] = result
                shown[folderId] = Self.state(result, liked: shown[folderId]?.liked ?? result.liked)
                onChanged(folderId, result.likeCount)
            } catch APIError.loginRequired, APIError.authExpired {
                if started == revision { shown[folderId] = confirmed[folderId] }
                return .loginRequired
            } catch {
                guard started == session.revision else { return nil }
                shown[folderId] = confirmed[folderId]
                message = Self.message(for: error)
                return nil
            }
        }
        return .done
    }

    /// 서버 상태에서 `liked`로 바꾸면 보일 값
    private static func state(_ server: ListLikeState, liked: Bool) -> ListLikeState {
        let delta = liked == server.liked ? 0 : liked ? 1 : -1
        return ListLikeState(folderId: server.folderId, liked: liked, likeCount: max(server.likeCount + delta, 0))
    }

    private func forgetOtherLogin() {
        guard revision != session.revision else { return }
        revision = session.revision
        shown = [:]
        confirmed = [:]
        message = nil
    }

    private static func message(for error: Error) -> String {
        guard case .client(let code, _)? = error as? APIError else { return failureMessage }
        return switch code {
        case "PLACE_OWN_LIST_LIKE": "내 리스트에는 좋아요를 누를 수 없어요"
        case "PLACE_LIST_NOT_FOUND": "지금은 볼 수 없는 리스트예요"
        default: failureMessage
        }
    }
}
