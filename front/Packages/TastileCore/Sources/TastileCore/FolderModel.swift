import Foundation
import Observation

/// 즐겨찾기 폴더 (place-bookmark-folders.md "앱"). 바꾼 뒤에는 서버 목록을 다시 받는다 (가게 수·업종·순서는 서버가 정한다).
/// 로그아웃하면(`load`) 비운다.
@MainActor @Observable
public final class FolderModel {
    public static let failureMessage = "저장하지 못했어요"
    public static let checkFailureMessage = "들어 있는 리스트를 확인하지 못했어요"
    public static let maxNameLength = 20
    public static let defaultEmoji = "📁"
    /// 고를 수 있는 폴더 그림
    public static let emojis = ["📁", "🍜", "🍚", "🍣", "🍖", "🍗", "🥟", "🍕", "🍰", "☕", "🍺", "🧳", "🏖️", "❤️", "⭐", "🎉"]

    public private(set) var folders: [BookmarkFolder] = []
    public private(set) var loadFailed = false
    /// 폴더 안 가게 (아직 안 불렀으면 없다)
    public private(set) var places: [Int: [PlaceSummary]] = [:]
    public private(set) var failedPlaces: Set<Int> = []
    /// `폴더에 넣기` 창을 띄운 가게
    public private(set) var picking: PlaceSummary?
    /// `picking` 이 들어 있는 폴더
    public private(set) var checked: Set<Int> = []
    public private(set) var message: String?
    /// 체크 표시를 받지 못했다. `message`와 따로 두어 다른 문구를 덮지 않고, 창을 닫거나 받아 올 때까지 남는다
    public private(set) var checkFailed = false
    /// 창을 띄울 때마다 오른다: 닫은 창의 늦은 응답을 버린다
    private var window = 0
    /// 창을 띄운 뒤 사용자가 바꾼 폴더: 늦게 온 체크 응답이 덮어쓰지 않는다
    private var changed: Set<Int> = []
    /// 넣기·빼기가 성공한 뒤의 상태와 받아 온 체크 응답. 실패하면 이 상태로 되돌린다
    private var confirmed: [Int: Bool] = [:]
    private var fetched: Set<Int>?

    /// 폴더에 넣으면 저장(하트)도 된다: 저장 목록을 다시 받게 한다
    private let onPlaceSaved: @MainActor () -> Void
    /// 폴더나 그 안의 가게가 바뀐 뒤: 둘러보기 목록을 다시 받게 한다
    private let onChanged: @MainActor () -> Void
    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel, onPlaceSaved: @escaping @MainActor () -> Void,
                onChanged: @escaping @MainActor () -> Void = {}) {
        self.api = api
        self.session = session
        self.onPlaceSaved = onPlaceSaved
        self.onChanged = onChanged
    }

    /// 서버와 같은 규칙: 앞뒤 공백을 지운 1~20자 (코드 포인트로 센다)
    public static func canSave(name: String) -> Bool {
        let count = trimmed(name).unicodeScalars.count
        return count >= 1 && count <= maxNameLength
    }

    public func folder(_ id: Int) -> BookmarkFolder? { folders.first { $0.id == id } }

    public func load() async {
        guard session.isLoggedIn else {
            reset()
            return
        }
        let revision = session.revision
        do {
            let list = try await withToken { try await self.api.bookmarkFolders(token: $0) }
            guard revision == session.revision else { return }
            folders = list
            loadFailed = false
        } catch {
            guard revision == session.revision else { return }
            loadFailed = true
        }
    }

    public func loadPlaces(folderId: Int) async {
        let revision = session.revision
        do {
            let list = try await withToken { try await self.api.bookmarkFolderPlaces(folderId: folderId, token: $0) }
            guard revision == session.revision else { return }
            places[folderId] = list
            failedPlaces.remove(folderId)
        } catch {
            guard revision == session.revision else { return }
            failedPlaces.insert(folderId)
        }
    }

    // MARK: 폴더에 넣기 창

    public func pick(_ place: PlaceSummary) {
        picking = place
        resetChecks()
        message = nil
    }

    public func closePicker() {
        picking = nil
        resetChecks()
        message = nil
    }

    /// 창을 열 때: 폴더 목록과 체크 표시
    public func loadPicker() async {
        guard let place = picking else { return }
        let opened = window
        await load()
        do {
            let ids = try await withToken { try await self.api.bookmarkFolderIds(placeId: place.id, token: $0) }
            guard opened == window else { return }
            checkFailed = false
            fetched = Set(ids)
            checked = Set(ids).subtracting(changed).union(checked.intersection(changed))
        } catch APIError.loginRequired, APIError.authExpired {
            reset()
        } catch {
            if opened == window { checkFailed = true }
        }
    }

    /// 체크 상자: 바로 바꿔 보이고 실패하면 되돌린다
    public func toggle(folderId: Int) async {
        guard let place = picking else { return }
        let included = !checked.contains(folderId)
        check(folderId, included)
        let opened = window
        if await put(place, into: folderId, included: included) { await load() }
        else if opened == window { revert(folderId, attempted: included) }
    }

    // MARK: 만들기·고치기·지우기

    /// 창이 열려 있으면 만든 폴더에 그 가게를 넣는다
    public func create(name: String, emoji: String, visibility: FolderVisibility) async -> Bool {
        var created: BookmarkFolder?
        let ok = await run { token in
            created = try await self.api.createBookmarkFolder(name: Self.trimmed(name), emoji: emoji,
                                                              visibility: visibility, token: token)
        }
        guard ok, let created else { return false }
        let opened = window
        if let place = picking, await put(place, into: created.id, included: true), opened == window {
            check(created.id, true)
        }
        await load()
        return true
    }

    public func update(id: Int, name: String, emoji: String, visibility: FolderVisibility) async -> Bool {
        let ok = await run { token in
            try await self.api.updateBookmarkFolder(id: id, name: Self.trimmed(name), emoji: emoji,
                                                    visibility: visibility, token: token)
        }
        if ok { await load() }
        return ok
    }

    public func delete(id: Int) async -> Bool {
        let ok = await run { token in try await self.api.deleteBookmarkFolder(id: id, token: token) }
        if ok {
            places[id] = nil
            await load()
        }
        return ok
    }

    public func dismissMessage() { message = nil }

    private static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func check(_ folderId: Int, _ included: Bool) {
        changed.insert(folderId)
        if included { checked.insert(folderId) } else { checked.remove(folderId) }
    }

    /// 서버 상태를 알면 그 상태로, 모르면 누르기 전으로 되돌리고 늦게 올 응답에 맡긴다
    private func revert(_ folderId: Int, attempted: Bool) {
        if let known = confirmed[folderId] ?? fetched?.contains(folderId) {
            check(folderId, known)
        } else {
            check(folderId, !attempted)
            changed.remove(folderId)
        }
    }

    private func resetChecks() {
        checked = []
        changed = []
        confirmed = [:]
        fetched = nil
        checkFailed = false
        window += 1
    }

    private func put(_ place: PlaceSummary, into folderId: Int, included: Bool) async -> Bool {
        let opened = window
        let ok = await run { token in
            try await self.api.setFolderPlace(folderId: folderId, placeId: place.id, included: included, token: token)
        }
        if ok && opened == window { confirmed[folderId] = included }
        if ok && included { onPlaceSaved() }
        return ok
    }

    /// 쓰기 요청 하나. 실패하면 `message`를 남기고 false. 만료로 로그아웃되면 비운다
    private func run(_ call: (String) async throws -> Void) async -> Bool {
        message = nil
        do {
            try await withToken(call)
            onChanged()
            return true
        } catch APIError.loginRequired, APIError.authExpired {
            reset()
        } catch APIError.client(let code, _) {
            message = Self.message(for: code)
        } catch {
            message = Self.failureMessage
        }
        return false
    }

    private static func message(for errorCode: String?) -> String {
        switch errorCode {
        case "PLACE_FOLDER_NAME_DUPLICATE": "같은 이름의 리스트가 있어요"
        case "PLACE_FOLDER_LIMIT": "리스트는 50개까지 만들 수 있어요"
        case "PLACE_FOLDER_PLACE_LIMIT": "한 리스트에는 500곳까지 넣을 수 있어요"
        case "PLACE_BOOKMARK_LIMIT": "저장은 500곳까지 할 수 있어요"
        case "PLACE_INVALID_FOLDER": "리스트 이름이나 그림을 확인해 주세요"
        case "PLACE_FOLDER_NOT_FOUND": "리스트를 찾을 수 없어요"
        default: failureMessage
        }
    }

    private func reset() {
        folders = []
        places = [:]
        failedPlaces = []
        loadFailed = false
        closePicker()
    }

    private func withToken<T>(_ call: (String) async throws -> T) async throws -> T {
        try await session.authorized { token in
            guard let token else { throw APIError.loginRequired }
            return try await call(token)
        }
    }
}
