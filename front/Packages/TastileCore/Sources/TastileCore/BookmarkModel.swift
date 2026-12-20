import Foundation
import Observation

/// 즐겨찾기 (place-bookmarks.md "화면"). 하트를 누르면 바로 바꿔 보이고 서버에 보낸다.
/// - 실패하면 서버에 마지막으로 반영된 상태로 되돌리고 "저장하지 못했어요"
/// - 연속으로 눌러도 가게마다 요청은 하나씩만 보내고, 끝날 때마다 마지막으로 누른 상태와 다르면 다시 보낸다
/// - 로그아웃하면(`load`) 비운다
@MainActor @Observable
public final class BookmarkModel {
    public enum Outcome: Equatable, Sendable { case done, loginRequired }

    public static let failureMessage = "저장하지 못했어요"

    /// 화면에 보이는 저장 상태 (누르면 바로 바뀐다)
    public private(set) var savedIds: Set<Int> = []
    public private(set) var message: String?
    public private(set) var loadFailed = false
    /// 서버에 반영된 뒤 (지도가 돌아오면 다시 부르게 한다)
    public var onChanged: @MainActor () -> Void
    /// 하트를 켜서 저장이 서버에 반영된 뒤 (폴더 고르기 창을 띄운다)
    public var onSaved: @MainActor (PlaceSummary) -> Void = { _ in }

    /// 최근 저장 순. 해제한 가게도 실패하면 제자리로 돌아오도록 남겨 두고 `items`에서 거른다
    private var entries: [PlaceSummary] = []
    /// 서버에 반영된 저장 상태
    private var confirmed: Set<Int> = []
    /// 요청을 보내는 중인 가게
    private var syncing: Set<Int> = []

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel, onChanged: @escaping @MainActor () -> Void) {
        self.api = api
        self.session = session
        self.onChanged = onChanged
    }

    /// 내 기록의 즐겨찾기 목록 (최근 저장 순)
    public var items: [PlaceSummary] { entries.filter { savedIds.contains($0.id) } }

    public func isSaved(_ placeId: Int) -> Bool { savedIds.contains(placeId) }

    /// 앱을 켤 때·로그인 상태가 바뀔 때·탭을 열 때. 로그아웃이면 비운다. 실패하면 지금 목록을 두고 `loadFailed`.
    public func load() async {
        guard session.isLoggedIn else {
            reset()
            return
        }
        let revision = session.revision
        do {
            let list = try await withToken { try await self.api.bookmarks(token: $0) }
            guard revision == session.revision else { return }
            entries = list
            confirmed = Set(list.map(\.id))
            // 보내는 중인 가게는 누른 상태를 유지한다
            savedIds = confirmed.subtracting(syncing).union(savedIds.intersection(syncing))
            loadFailed = false
        } catch {
            guard revision == session.revision else { return }
            loadFailed = true
        }
    }

    /// 하트를 눌렀을 때. 비로그인이면 아무것도 바꾸지 않고 `.loginRequired`.
    /// 실패는 `message`를 남기고 nil (만료로 로그아웃되면 `.loginRequired`).
    public func toggle(_ place: PlaceSummary) async -> Outcome? {
        guard session.accessToken != nil else { return .loginRequired }
        message = nil
        show(place, saved: !savedIds.contains(place.id))
        guard !syncing.contains(place.id) else { return .done } // 보내는 중인 요청이 끝나면 마지막 상태를 보낸다
        return await sync(place)
    }

    public func dismissMessage() { message = nil }

    private func sync(_ place: PlaceSummary) async -> Outcome? {
        let id = place.id
        let revision = session.revision
        syncing.insert(id)
        defer { syncing.remove(id) }
        var changed = false
        while savedIds.contains(id) != confirmed.contains(id) {
            let target = savedIds.contains(id)
            do {
                try await withToken { try await self.api.setBookmark(placeId: id, saved: target, token: $0) }
            } catch APIError.loginRequired, APIError.authExpired {
                // 만료로 로그아웃됐다: 누른 것을 되돌리고 로그인 화면으로
                show(place, saved: confirmed.contains(id))
                return .loginRequired
            } catch {
                guard revision == session.revision else { return nil } // 그 사이 로그아웃: 비운 상태 그대로
                show(place, saved: confirmed.contains(id))
                if changed { onChanged() }
                message = Self.failureMessage
                return nil
            }
            guard revision == session.revision else { return nil }
            if target { confirmed.insert(id) } else { confirmed.remove(id) }
            changed = true
        }
        if changed { onChanged() }
        if changed, savedIds.contains(id) { onSaved(place) }
        return .done
    }

    /// 화면 상태만 바꾼다. 저장이면 목록 맨 앞으로 (이미 있으면 옮긴다)
    private func show(_ place: PlaceSummary, saved: Bool) {
        if saved {
            savedIds.insert(place.id)
            if !confirmed.contains(place.id) || !entries.contains(where: { $0.id == place.id }) {
                entries.removeAll { $0.id == place.id }
                entries.insert(place, at: 0)
            }
        } else {
            savedIds.remove(place.id)
        }
    }

    private func reset() {
        entries = []
        savedIds = []
        confirmed = []
        message = nil
        loadFailed = false
    }

    private func withToken<T>(_ call: (String) async throws -> T) async throws -> T {
        try await session.authorized { token in
            guard let token else { throw APIError.loginRequired }
            return try await call(token)
        }
    }
}
