import SwiftUI
import TastileCore

/// 내 기록 탭 (front-meok-levels-hero.md): 주인공 영역 + 레벨 카드 + 버튼 두 개 + 내 폴더 (place-bookmark-folders.md).
/// 로그인 전에는 주인공 영역과 로그인 버튼.
struct RecordsScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
        case myReviews
        case allSaved
        case folder(Int)
    }

    let bookmarks: BookmarkModel
    let folders: FolderModel
    let myReviews: MyReviewsModel
    let session: SessionModel
    let naver: NaverAuth
    let api: TastileAPI
    let onLogin: () -> Void
    let onProfile: () -> Void
    let onReviewed: () -> Void
    /// `지도에서 찾아보기`·`리뷰 쓰기`: 지도 탭으로 옮긴다
    let onShowMap: () -> Void
    /// 즐겨찾기 가게를 눌렀을 때: 지도 탭에서 그 가게를 고른다
    let onSelectPlace: (PlaceSummary) -> Void
    /// 다른 탭에서 `내 폴더`로 오라고 한 횟수: 열려 있던 화면을 닫는다
    let foldersRequest: Int

    @State private var path: [Route] = []
    /// 주인공 영역이 상태 막대 뒤로 지나간 비율 (상태 막대 색)
    @State private var heroPassed = 0.0
    @State private var handledFoldersRequest = 0

    var body: some View {
        NavigationStack(path: $path) {
            // 로그인 전에도 스크롤한다: 큰 글꼴에서 버튼이 잘리지 않게
            ScrollView {
                VStack(spacing: 0) {
                    if session.isLoggedIn {
                        tracked(hero).overlay(alignment: .topTrailing) { profileButton }
                        records.padding(DesignTokens.Space.md)
                    } else {
                        tracked(guestHero).overlay(alignment: .topTrailing) { profileButton }
                        guestButtons.padding(DesignTokens.Space.md)
                    }
                }
            }
            .refreshable { if session.isLoggedIn { await load() } }
            // 상태 막대 자리: 주인공 영역이 뒤에 있는 동안은 바로 아래 색을 잇고, 다 지나가면 바탕색이 된다
            .overlay(alignment: .top) {
                ZStack {
                    DesignTokens.heroTop
                    DesignTokens.heroBottom.opacity(heroPassed)
                }
                .ignoresSafeArea(edges: .top).frame(height: 0)
            }
            .background(DesignTokens.background.ignoresSafeArea())
            // 첫 화면에는 제목 줄이 없다. 제목은 상세·내 리뷰의 뒤로 버튼에 쓰인다
            .navigationTitle("내 기록")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .detail(let place):
                    PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin) {
                        if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
                    }
                case .review(let place):
                    ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                         onReviewed: { onReviewed() })) { outcome in
                        switch outcome {
                        case .reviewed: path = []
                        case .loginRequired: onLogin()
                        }
                    }
                case .myReviews:
                    myReviewsPage
                case .allSaved:
                    allSavedPage
                case .folder(let id):
                    FolderScreen(folderId: id, model: folders, onSelectPlace: onSelectPlace) { path = [] }
                }
            }
        }
        // 탭을 열 때마다·로그인 상태가 바뀔 때 서버 목록으로 맞춘다
        .task(id: session.revision) { await load() }
        // 가려져 있을 때는 onChange가 오지 않을 수 있어 onAppear에서도 확인한다
        .onChange(of: foldersRequest) { showFolders() }
        .onAppear { showFolders() }
        // 로그아웃하면 내 것만 보이는 화면을 닫는다
        .onChange(of: session.isLoggedIn) { _, loggedIn in if !loggedIn { path = [] } }
    }

    private func showFolders() {
        guard handledFoldersRequest != foldersRequest else { return }
        handledFoldersRequest = foldersRequest
        path = []
    }

    /// 스크롤 위치를 재서 상태 막대 색을 맞춘다
    private func tracked(_ hero: some View) -> some View {
        hero.background {
            GeometryReader { geo in
                let frame = geo.frame(in: .scrollView)
                Color.clear.onChange(of: TasteLevel.heroPassed(offset: frame.minY, height: frame.height),
                                     initial: true) { _, value in heroPassed = value }
            }
        }
    }

    private func load() async {
        async let saved: Void = bookmarks.load()
        async let reviews: Void = myReviews.load()
        async let mine: Void = folders.load()
        _ = await (saved, reviews, mine)
    }

    /// 주인공 영역 오른쪽 위에 띄운다. 영역과 함께 스크롤돼 목록의 버튼을 가리지 않는다
    private var profileButton: some View {
        Button(action: onProfile) {
            Text("🙂")
                .font(.system(size: DesignTokens.Size.tabIcon))
                .frame(width: DesignTokens.Size.profileButton, height: DesignTokens.Size.profileButton)
                .background(DesignTokens.primaryContainerSoft, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("프로필")
        .accessibilityIdentifier("records.profile")
        .padding(DesignTokens.Space.md)
    }

    /// 리뷰 수를 아직 모르면(불러오는 중·실패) 등급을 말하지 않는다
    private var hero: some View {
        let language = AppLanguage.device
        let level = myReviews.reviewCount.map(TasteLevel.level(reviewCount:))
        return HeroView(emoji: level?.emoji ?? CategoryLabel.allEmoji) {
            if let level {
                Text(level.name(language)).font(.rounded(.largeTitle)).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(level.line(language)).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                titlePills(language)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("records.hero")
    }

    @ViewBuilder
    private func titlePills(_ language: AppLanguage) -> some View {
        if !myReviews.titles.isEmpty {
            FlowLayout {
                ForEach(myReviews.titles, id: \.self) { title in
                    TitlePill(text: title.name(language))
                        .accessibilityIdentifier("records.title.\(title.code)")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var records: some View {
        VStack(spacing: DesignTokens.Space.md) {
            if let count = myReviews.reviewCount { LevelCard(reviewCount: count) }
            HStack(spacing: DesignTokens.Space.sm) {
                actionCard("✍️ 리뷰 쓰기", detail: "리뷰 \(myReviews.reviewCountText)개",
                           id: "records.writeReview", action: onShowMap)
                actionCard("🗂 내 리뷰", detail: "\(myReviews.reviewCountText)개 보기",
                           id: "records.myReviews") { path.append(.myReviews) }
            }
            Text("📁 내 폴더")
                .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if folders.loadFailed { ErrorText(message: "폴더를 불러오지 못했어요") }
            FolderRow(folders: folders.folders, savedCount: bookmarks.items.count,
                      onAll: { path.append(.allSaved) }, onOpen: { path.append(.folder($0.id)) })
        }
    }

    private var allSavedPage: some View {
        ScrollView {
            bookmarkList.padding(DesignTokens.Space.md)
        }
        .refreshable { await bookmarks.load() }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("저장한 맛집 전체")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func actionCard(_ title: String, detail: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: DesignTokens.Space.xs) {
                Text(title).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface)
                Text(detail).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
            .multilineTextAlignment(.center)
            .padding(DesignTokens.Space.sm)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.actionCard, maxHeight: .infinity)
            .whiteCard(radius: DesignTokens.Radius.panel)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }

    private var myReviewsPage: some View {
        ScrollView {
            MyReviewsList(model: myReviews, onOpen: { path.append(.detail($0)) }, onShowMap: onShowMap)
                .padding(DesignTokens.Space.md)
        }
        .refreshable { await myReviews.load() }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("내 리뷰")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    @ViewBuilder
    private var bookmarkList: some View {
        if !bookmarks.items.isEmpty {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                ForEach(bookmarks.items) { place in card(place) }
            }
        } else if bookmarks.loadFailed {
            EmptyState(emoji: "💛", text: "즐겨찾기를 불러오지 못했어요", id: "bookmarks.empty") {
                Button("다시 시도") { Task { await bookmarks.load() } }
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
            }
        } else {
            EmptyState(emoji: "💛", text: "아직 즐겨찾기가 없어요", id: "bookmarks.empty") {
                Button("지도에서 찾아보기", action: onShowMap)
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("bookmarks.showMap")
            }
        }
    }

    /// 지도 시트의 가게 카드와 같은 모양
    private func card(_ place: PlaceSummary) -> some View {
        HStack(spacing: 0) {
            Button { onSelectPlace(place) } label: { PlaceRow(item: place) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("bookmarks.row.\(place.id)")
            BookmarkButton(place: place, bookmarks: bookmarks, onLogin: onLogin)
            PlaceMenu(place: place)
                .padding(.trailing, DesignTokens.Space.sm)
        }
        .whiteCard()
    }

    private var guestHero: some View {
        HeroView(emoji: TasteLevel.baby.emoji) {
            Text("리뷰를 남기면 먹린이 탈출!").font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("records.hero")
    }

    /// 로그인 전: 레벨 카드 자리에서 로그인 화면으로 보낸다
    private var guestButtons: some View {
        VStack(spacing: DesignTokens.Space.md) {
            Button("카카오로 시작하기", action: onLogin)
                .buttonStyle(KakaoButtonStyle())
                .accessibilityIdentifier("records.kakao")
            Button("이메일로 로그인", action: onLogin)
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("records.email")
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("records.guest")
    }
}
