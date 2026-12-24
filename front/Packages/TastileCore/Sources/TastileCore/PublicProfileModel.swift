import Foundation
import Observation

/// `○○님의 맛집`. 보이는 공개 리스트가 없는 사람은 `notFound`.
@MainActor @Observable
public final class PublicProfileModel {
    public enum State: Equatable, Sendable { case loading, loaded, notFound, failed }

    public let userId: Int
    public private(set) var profile: PublicProfile?
    public private(set) var state: State = .loading

    private let api: TastileAPI

    public init(userId: Int, api: TastileAPI) {
        self.userId = userId
        self.api = api
    }

    public func load() async {
        do {
            profile = try await api.publicProfile(userId: userId)
            state = .loaded
        } catch is CancellationError {
            return
        } catch APIError.client(let code, _) where code == "PLACE_PROFILE_NOT_FOUND" {
            profile = nil
            state = .notFound
        } catch {
            if profile == nil { state = .failed }
        }
    }
}
