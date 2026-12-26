import SwiftUI
import TastileCore

/// 내 기록 탭 (front-meok-levels-hero.md): 주인공 영역 + 레벨 카드 + 버튼 두 개 + 내 폴더 (place-bookmark-folders.md).
/// 로그인 전에는 주인공 영역과 로그인 버튼.
/// 일기장 칸 (front-visit-diary.md 2절)
enum RecordsSegment: String, CaseIterable, Hashable {
    case diary, saved

    var title: String {
        switch self {
        case .diary: "일기"
        case .saved: "즐겨찾기"
        }
    }
}

struct RecordsScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
        case diary(MyReviewItem)
        case edit(MyReviewItem)
        case placeDiaries(PlaceSummary)
        case allSaved
        case folder(Int)
    }

    let bookmarks: BookmarkModel
    let folders: FolderModel
    let myReviews: MyReviewsModel
    let session: SessionModel
    let api: TastileAPI
    let onLogin: () -> Void
    let onProfile: () -> Void
    let onReviewed: () -> Void
    /// 즐겨찾기가 비었을 때 `맛집 둘러보기`: 맛집 리스트 탭으로 옮긴다
    let onBrowse: () -> Void
    /// 다른 탭에서 `내 폴더`로 오라고 한 횟수: 열려 있던 화면을 닫는다
    let foldersRequest: Int
    /// 고른 칸 (앱을 다시 켜면 `일기`로 돌아간다)
    @Binding var segment: RecordsSegment

    @State private var path: [Route] = []
    /// 주인공 영역이 상태 막대 뒤로 지나간 비율 (상태 막대 색)
    @State private var heroPassed = 0.0
    @State private var handledFoldersRequest = 0
    /// 일기를 쓸 가게 찾기 (front-list-first.md 3). 가게 결과만 보인다
    @State private var placeSearch: SearchModel?

    var body: some View {
        NavigationStack(path: $path) {
            // 로그인 전에도 스크롤한다: 큰 글꼴에서 버튼이 잘리지 않게
            ScrollView {
                VStack(spacing: 0) {
                    if session.isLoggedIn {
                        tracked(hero).overlay(alignment: .topTrailing) {
                            HStack(spacing: 0) {
                                writeButton
                                profileButton
                            }
                        }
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
                    PlaceDetailScreen(place: place, api: api, bookmarks: bookmarks, onLogin: onLogin,
                                      onWriteReview: { if session.isLoggedIn { path.append(.review(place)) } else { onLogin() } },
                                      myDiaryCount: myReviews.visitCount(placeId: place.id),
                                      onMyDiaries: { path.append(.placeDiaries(place)) })
                case .review(let place):
                    ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                         onReviewed: { onReviewed() })) { outcome in
                        switch outcome {
                        case .reviewed: path = []
                        case .loginRequired: onLogin()
                        }
                    }
                case .diary(let item):
                    DiaryDetailScreen(item: item, model: myReviews, onOpenPlace: { path.append(.detail($0)) },
                                      onEdit: { path.append(.edit($0)) }, onDeleted: { path.removeLast() })
                case .edit(let item):
                    ReviewWriteScreen(model: ReviewModel(place: item.place, api: api, session: session, editing: item,
                                                         onReviewed: { onReviewed() })) { outcome in
                        switch outcome {
                        case .reviewed: path = []
                        case .loginRequired: onLogin()
                        }
                    }
                case .placeDiaries(let place):
                    PlaceDiariesScreen(place: place, model: myReviews, onOpen: { path.append(.diary($0)) },
                                       onWrite: { path.append(.review(place)) })
                case .allSaved:
                    allSavedPage
                case .folder(let id):
                    FolderScreen(folderId: id, model: folders, onSelectPlace: { path.append(.detail($0)) }) { path = [] }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { placeSearch != nil }, set: { if !$0 { placeSearch = nil } })) {
            if let placeSearch {
                SearchScreen(model: placeSearch, prompt: "가게 이름", hint: "일기를 쓸 가게를 찾아요",
                             onSelect: pickPlace, onClose: { self.placeSearch = nil })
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

    private func findPlace() { placeSearch = SearchModel(api: api, placesOnly: true) }

    /// 고른 가게로 바로 일기 쓰기 화면을 연다. 저장하면 일기장으로 돌아온다
    private func pickPlace(_ item: SearchItem) {
        placeSearch = nil
        guard let place = item.place else { return }
        path = [.review(place)]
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

    /// 로그인했을 때만 보인다: 가게를 찾아 바로 일기를 쓴다
    private var writeButton: some View {
        Button("+ 일기 쓰기", action: findPlace)
            .font(.rounded(.subheadline, weight: .semibold))
            .foregroundStyle(DesignTokens.onSurface)
            .padding(.horizontal, DesignTokens.Space.md)
            .frame(minHeight: DesignTokens.Size.profileButton)
            .background(DesignTokens.primaryContainerSoft, in: Capsule())
            .buttonStyle(.pressable)
            .accessibilityIdentifier("records.write")
    }

    /// 가게 수를 아직 모르면(불러오는 중·실패) 등급을 말하지 않는다
    private var hero: some View {
        let language = AppLanguage.device
        let level = myReviews.level
        return HeroView(emoji: level?.emoji ?? CategoryLabel.allEmoji) {
            if let level {
                Text(level.name(language)).font(.rounded(.largeTitle)).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(level.line(language)).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                Text(myReviews.countLine).font(.footnote).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityIdentifier("records.countLine")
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
            if let count = myReviews.placeCount { LevelCard(placeCount: count) }
            if !myReviews.visited.isEmpty {
                ConquestBoardView(model: myReviews) { path.append(.placeDiaries($0)) }
            }
            Picker("보기", selection: $segment) {
                ForEach(RecordsSegment.allCases, id: \.self) { item in
                    Text(item.title).tag(item).accessibilityIdentifier("records.segment.\(item.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("records.segment")
            switch segment {
            case .diary:
                DiaryList(model: myReviews, onOpen: { path.append(.diary($0)) }, onWrite: findPlace)
            case .saved:
                saved
            }
        }
    }


    private var saved: some View {
        VStack(spacing: DesignTokens.Space.md) {
            Text("📁 내 맛집 리스트")
                .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if folders.loadFailed { ErrorText(message: "리스트를 불러오지 못했어요") }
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
                Button("맛집 둘러보기", action: onBrowse)
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("bookmarks.browse")
            }
        }
    }

    /// 즐겨찾기 가게 카드
    private func card(_ place: PlaceSummary) -> some View {
        HStack(spacing: 0) {
            Button { path.append(.detail(place)) } label: { PlaceRow(item: place) }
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
            Text("첫 일기를 쓰면 먹린이 탈출!").font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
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
