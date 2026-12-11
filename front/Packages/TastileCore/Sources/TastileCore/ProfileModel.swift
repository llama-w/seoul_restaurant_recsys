import Foundation
import Observation

/// 내 정보의 닉네임과 "음식 취향 바꾸기" (user-onboarding.md). 닉네임은 본인의 내 정보에만 보인다.
@MainActor @Observable
public final class ProfileModel {
    public private(set) var nickname: String?
    public private(set) var nicknameMessage: String?
    public private(set) var foodTypes: FoodTypes?
    public private(set) var likes = FoodPicker()
    public private(set) var dislikes = FoodPicker()
    public private(set) var tasteMessage: String?
    public private(set) var isSaving = false
    /// 취향을 저장한 뒤 (지도를 다시 부른다)
    public var onTasteSaved: @MainActor () -> Void

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel, onTasteSaved: @escaping @MainActor () -> Void) {
        self.api = api
        self.session = session
        self.onTasteSaved = onTasteSaved
    }

    /// 내 정보를 열 때와 로그인 상태가 바뀔 때. 로그아웃이면 지운다. 실패하면 닉네임 줄을 비워 둔다.
    public func load() async {
        guard session.isLoggedIn else {
            nickname = nil
            return
        }
        nickname = try? await withToken { try await self.api.me(token: $0) }.nickname
    }

    /// 서버가 앞뒤 공백 제거·검증을 한다. 실패하면 `nicknameMessage`
    public func saveNickname(_ raw: String) async -> Bool {
        nicknameMessage = nil
        do {
            nickname = try await withToken { try await self.api.updateNickname(raw, token: $0) }.nickname
            return true
        } catch {
            nicknameMessage = Self.nicknameMessage(for: error)
            return false
        }
    }

    /// "음식 취향 바꾸기"를 열 때: 음식 목록과 저장된 취향을 불러온다.
    public func loadTaste() async -> Bool {
        tasteMessage = nil
        do {
            async let types = api.foodTypes()
            let saved = try await withToken { try await self.api.preferences(token: $0) }
            foodTypes = try await types
            likes = FoodPicker(selected: saved.likes, blocked: Set(saved.dislikes))
            dislikes = FoodPicker(selected: saved.dislikes, blocked: Set(saved.likes))
            return true
        } catch {
            tasteMessage = "잠시 후 다시 시도해 주세요"
            return false
        }
    }

    public func toggleLike(_ code: String) {
        likes.toggle(code)
        dislikes.blocked = Set(likes.selected)
    }

    /// 최애로 고른 음식은 고를 수 없다
    public func toggleDislike(_ code: String) {
        dislikes.toggle(code)
        likes.blocked = Set(dislikes.selected)
    }

    public func saveTaste() async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        tasteMessage = nil
        defer { isSaving = false }
        do {
            let (l, d) = (likes.selected, dislikes.selected)
            _ = try await withToken { try await self.api.savePreferences(likes: l, dislikes: d, token: $0) }
            onTasteSaved()
            return true
        } catch {
            tasteMessage = "잠시 후 다시 시도해 주세요"
            return false
        }
    }

    private func withToken<T>(_ call: (String) async throws -> T) async throws -> T {
        try await session.authorized { token in
            guard let token else { throw APIError.loginRequired }
            return try await call(token)
        }
    }

    private static func nicknameMessage(for error: Error) -> String {
        guard case .client(let code, _)? = error as? APIError else { return "잠시 후 다시 시도해 주세요" }
        switch code {
        case "AUTH_NICKNAME_TAKEN": return "이미 쓰고 있는 닉네임이에요"
        case "AUTH_INVALID_NICKNAME": return "2~12자 한글·영문·숫자로 입력해 주세요"
        default: return "잠시 후 다시 시도해 주세요"
        }
    }
}
