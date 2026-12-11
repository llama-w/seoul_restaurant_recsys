import Foundation
import Observation

/// 온보딩 (user-onboarding.md "화면"): 아직 온보딩을 마치지 않은 로그인 계정에 한 화면을 한 번 보여 준다.
/// `시작하기`(0개여도)나 `건너뛰기`를 누르면 완료로 저장한다. 불러오지 못하면 막지 않는다.
@MainActor @Observable
public final class OnboardingModel {
    public private(set) var isPresented = false
    public private(set) var foodTypes: FoodTypes?
    /// `더 보기`를 눌렀는지 (처음에는 많이 찾는 음식만)
    public private(set) var showsAll = false
    public private(set) var picker = FoodPicker()
    public private(set) var isSaving = false
    public private(set) var message: String?
    /// 저장하고 닫힌 뒤 (지도를 다시 부른다)
    public var onFinished: @MainActor () -> Void

    private let api: TastileAPI
    private let session: SessionModel

    public init(api: TastileAPI, session: SessionModel, onFinished: @escaping @MainActor () -> Void) {
        self.api = api
        self.session = session
        self.onFinished = onFinished
    }

    /// 보일 버튼 묶음: 처음에는 제목 없는 한 묶음(많이 찾는 순), `더 보기` 뒤에는 종류별 제목과 전부
    public var visibleGroups: [FoodTypeGroup] {
        guard let foodTypes else { return [] }
        return showsAll ? foodTypes.groups : [FoodTypeGroup(name: "", items: foodTypes.featuredTypes)]
    }

    /// 앱이 켜졌을 때와 로그인 상태가 바뀔 때 부른다.
    public func check() async {
        guard session.isLoggedIn else {
            isPresented = false
            return
        }
        do {
            let preferences = try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                return try await api.preferences(token: token)
            }
            guard !preferences.onboarded else {
                isPresented = false
                return
            }
            foodTypes = try await api.foodTypes()
            picker = FoodPicker()
            showsAll = false
            message = nil
            isPresented = true
        } catch {
            isPresented = false // 불러오지 못하면 막지 않고 지도를 보여 준다
        }
    }

    public func showAll() { showsAll = true }

    public func toggle(_ code: String) { picker.toggle(code) }

    public func start() async { await finish(likes: picker.selected) }

    public func skip() async { await finish(likes: []) }

    private func finish(likes: [String]) async {
        guard !isSaving else { return }
        isSaving = true
        message = nil
        defer { isSaving = false }
        do {
            _ = try await session.authorized { token in
                guard let token else { throw APIError.loginRequired }
                return try await api.savePreferences(likes: likes, dislikes: [], token: token)
            }
            isPresented = false
            onFinished()
        } catch APIError.authExpired, APIError.loginRequired {
            isPresented = false // 로그아웃됐다
        } catch {
            message = "잠시 후 다시 시도해 주세요"
        }
    }
}
