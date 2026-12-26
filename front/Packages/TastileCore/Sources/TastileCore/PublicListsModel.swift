import Foundation
import Observation

/// 둘러보기 목록 (place-public-lists.md "앱"). 로그인 없이 본다.
/// 쪽을 넘기는 사이 좋아요 수가 바뀌면 같은 리스트가 다시 올 수 있어 id로 뺀다.
@MainActor @Observable
public final class PublicListsModel {
    public enum State: Equatable, Sendable { case loading, loaded, empty, failed }

    public private(set) var sort: PublicListSort = .popular
    public private(set) var cards: [PublicListCard] = []
    public private(set) var state: State = .loading
    public private(set) var loadingMore = false
    public private(set) var moreFailed = false
    private var nextCursor: String?
    /// 첫 쪽을 다시 받을 때마다 오른다: 앞 요청의 늦은 응답을 버린다
    private var generation = 0
    private var stale = true

    private let api: TastileAPI

    public init(api: TastileAPI) {
        self.api = api
    }

    public var hasMore: Bool { nextCursor != nil }

    /// 탭이 보일 때: 처음이거나, 바뀐 것이 있거나, 지난번에 실패했으면 다시 받는다
    public func appear() async {
        if stale || state == .failed { await load() }
    }

    /// `markStale` 횟수. 탭이 보이는 채로 폴더가 바뀌면 화면이 이 값을 보고 `appear()`를 부른다
    public private(set) var changeCount = 0

    /// 내 폴더를 바꿨거나 신고했다
    public func markStale() {
        stale = true
        changeCount += 1
    }

    /// 첫 쪽. 실패해도 받아 둔 카드는 둔다
    public func load() async {
        generation += 1
        let started = generation
        stale = false
        loadingMore = false
        if cards.isEmpty { state = .loading }
        do {
            let page = try await api.publicLists(sort: sort, cursor: nil)
            guard started == generation else { return }
            cards = page.items
            nextCursor = page.nextCursor
            moreFailed = false
            state = cards.isEmpty ? .empty : .loaded
        } catch is CancellationError {
            if started == generation { stale = true }
        } catch {
            guard started == generation else { return }
            if cards.isEmpty { state = .failed } else { stale = true }
        }
    }

    public func select(_ sort: PublicListSort) async {
        guard sort != self.sort else { return }
        self.sort = sort
        cards = []
        nextCursor = nil
        moreFailed = false
        await load()
    }

    /// 다음 쪽. 새 리스트가 하나도 없으면 그다음 쪽까지 받는다
    public func loadMore() async {
        guard !loadingMore, nextCursor != nil else { return }
        let started = generation
        loadingMore = true
        moreFailed = false
        defer { if started == generation { loadingMore = false } }
        while let cursor = nextCursor {
            do {
                let page = try await api.publicLists(sort: sort, cursor: cursor)
                guard started == generation else { return }
                var known = Set(cards.map(\.folderId))
                let fresh = page.items.filter { known.insert($0.folderId).inserted }
                cards += fresh
                nextCursor = page.nextCursor
                if !fresh.isEmpty { return }
            } catch is CancellationError {
                return
            } catch {
                if started == generation { moreFailed = true }
                return
            }
        }
    }

    public func setLikeCount(folderId: Int, _ count: Int) {
        if let index = cards.firstIndex(where: { $0.folderId == folderId }) { cards[index].likeCount = count }
    }
}
