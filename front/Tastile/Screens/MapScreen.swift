import SwiftUI
import TastileCore
import UIKit

/// 지도 탭: 지도 홈 → 식당 상세 → 리뷰 쓰기 (같은 NavigationStack이라 뒤로 가면 지도·선택·시트 상태가 그대로다).
struct MapScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
        case placeDiaries(PlaceSummary)
        case diary(MyReviewItem)
        case edit(MyReviewItem)
    }

    let model: MapModel
    let location: LocationModel
    let session: SessionModel
    let naver: NaverAuth
    let api: TastileAPI
    let bookmarks: BookmarkModel
    /// 가게 상세의 `내 일기 N편`
    let myReviews: MyReviewsModel
    /// 로그인 화면을 띄운다 (닫히면 이 스택의 화면 그대로 돌아온다)
    let onLogin: () -> Void
    /// 리뷰를 등록했을 때 (지도 새로고침, 먹 등급)
    let onReviewed: () -> Void

    static let collapsedSheetHeight: CGFloat = 200
    /// 지도 위 검색·정렬 줄과 업종 줄이 가리는 높이 (상단 안전 영역 아래, 위 여백 포함). 고른 핀을 이 아래로 옮긴다
    static let overlayHeight: CGFloat = DesignTokens.Space.sm + DesignTokens.Size.searchRow
        + DesignTokens.Space.sm + DesignTokens.Size.categoryPill
    static let locateButtonSize: CGFloat = 44
    @State private var expanded = false
    @State private var path: [Route] = []
    /// 검색 화면 (열 때마다 새 모델: 지난 검색어를 남기지 않는다)
    @State private var search: SearchModel?
    /// 이미 화면에 반영한 `model.focusCount`
    @State private var handledFocus = 0

    var body: some View {
        NavigationStack(path: $path) {
            home
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .detail(let place):
                        PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin,
                                          onWriteReview: { writeReview(place) },
                                          myDiaryCount: myReviews.visitCount(placeId: place.id),
                                          onMyDiaries: { path.append(.placeDiaries(place)) })
                    case .review(let place):
                        write(ReviewModel(place: place, api: api, session: session, onReviewed: { onReviewed() }))
                    case .placeDiaries(let place):
                        PlaceDiariesScreen(place: place, model: myReviews, onOpen: { path.append(.diary($0)) },
                                           onWrite: { writeReview(place) })
                    case .diary(let item):
                        DiaryDetailScreen(item: item, model: myReviews, onOpenPlace: { path.append(.detail($0)) },
                                          onEdit: { path.append(.edit($0)) }, onDeleted: { path.removeLast() })
                    case .edit(let item):
                        write(ReviewModel(place: item.place, api: api, session: session, editing: item,
                                          onReviewed: { onReviewed() }))
                    }
                }
        }
    }

    private func write(_ model: ReviewModel) -> some View {
        ReviewWriteScreen(model: model) { outcome in
            switch outcome {
            case .reviewed: path = []
            case .loginRequired: onLogin()
            }
        }
    }

    /// 즐겨찾기에서 가게를 골랐을 때: 열려 있던 상세·검색을 닫고 시트를 접어 핀이 보이게 한다
    private func showFocusedPlace() {
        guard handledFocus != model.focusCount else { return }
        handledFocus = model.focusCount
        path = []
        search = nil
        expanded = false
    }

    /// 검색 결과: 그 위치로 지도를 옮기고(멈추면 추천을 한 번 부른다), 가게면 상세도 연다. 고른 업종은 그대로다.
    private func open(_ item: SearchItem) {
        search = nil
        model.moveTo(item.coordinate, zoom: item.type.zoom, byUser: true)
        if let place = item.place { path.append(.detail(place)) }
    }

    /// 비로그인이면 로그인 화면으로 (로그인하면 이 상세로 돌아온다)
    private func writeReview(_ place: PlaceSummary) {
        if session.isLoggedIn { path.append(.review(place)) } else { onLogin() }
    }

    private var home: some View {
        GeometryReader { geo in
            let sheetHeight = expanded ? geo.size.height * 0.62 : Self.collapsedSheetHeight
            ZStack(alignment: .bottom) {
                mapLayer(size: geo.size, sheetHeight: sheetHeight, topInset: geo.safeAreaInsets.top)
                VStack(spacing: DesignTokens.Space.sm) {
                    SearchSortCard(activeSort: model.activeSort,
                                   onSearch: { search = SearchModel(api: api) },
                                   onTasteTap: model.tasteChipNeedsLogin ? onLogin : nil)
                        .padding(.horizontal, DesignTokens.Space.md)
                    CategoryRow(selected: model.selectedCategory) { model.selectCategory($0) }
                    Spacer()
                }
                .padding(.top, DesignTokens.Space.sm)
                bottomOverlay(sheetHeight: sheetHeight)
                PlaceSheet(model: model, bookmarks: bookmarks, expanded: $expanded, height: sheetHeight, onOpen: { item in
                    model.select(placeId: item.id)
                    path.append(.detail(item))
                }, onLogin: onLogin)
            }
            .animation(.easeOut(duration: DesignTokens.Motion.fast), value: model.toast)
            .animation(.easeOut(duration: DesignTokens.Motion.fast), value: location.notice)
            .animation(.easeOut(duration: DesignTokens.Motion.fast), value: model.alert)
        }
        .fullScreenCover(isPresented: Binding(get: { search != nil }, set: { if !$0 { search = nil } })) {
            if let search {
                SearchScreen(model: search, onSelect: open, onClose: { self.search = nil })
            }
        }
        .alert("위치 권한이 꺼져 있어요", isPresented: Binding(
            get: { location.showsSettingsPrompt }, set: { if !$0 { location.dismissSettingsPrompt() } })
        ) {
            Button("설정으로 가기") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("닫기", role: .cancel) {}
        } message: {
            Text("설정에서 위치 접근을 허용하면 내 위치로 옮길 수 있어요")
        }
        // 앱을 켤 때 한 번 위치 권한을 묻고 시작 위치를 정한다 (두 번째부터는 아무것도 하지 않는다)
        .task { await location.start() }
        // 가려져 있을 때는 onChange가 오지 않을 수 있어 onAppear에서도 확인한다
        .onChange(of: model.focusCount) { showFocusedPlace() }
        // 로그인·로그아웃·토큰 변경 뒤 새 상태로 다시 불러온다 (탭이 가려져 있어도)
        // 탭이 가려져 있을 때는 onChange가 오지 않을 수 있어 지도 탭으로 돌아올 때도 확인한다
        .onChange(of: session.revision) { model.reloadIfSessionChanged() }
        // 즐겨찾기를 바꾼 뒤 지도로 돌아오면(상세에서 뒤로, 다른 탭에서) 다시 부른다 (place-bookmarks.md)
        .onAppear {
            showFocusedPlace()
            model.reloadIfSessionChanged()
            model.reloadIfStale()
        }
    }

    /// 시트 바로 위: 토스트·알림 → (알림 알약 + 내 위치 버튼). 알림 알약이 있으면 토스트는 그 위에 뜬다.
    private func bottomOverlay(sheetHeight: CGFloat) -> some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Spacer()
            if let notice = location.notice {
                Toast(text: notice, identifier: "map.notice")
                    .transition(.opacity)
                    .task {
                        do {
                            try await Task.sleep(for: .seconds(3))
                            location.dismissNotice()
                        } catch {}
                    }
            }
            if let toast = model.toast {
                Toast(text: toast, identifier: "map.toast")
                    .transition(.opacity)
                    .task {
                        // 화면 전환으로 작업이 취소되면 닫지 않는다 (지도로 돌아오면 다시 2초)
                        do {
                            try await Task.sleep(for: .seconds(2))
                            model.dismissToast()
                        } catch {}
                    }
            }
            HStack(alignment: .bottom, spacing: DesignTokens.Space.sm) {
                if let alert = model.alert {
                    AlertPill(text: alert == .relogin ? "다시 로그인해 주세요" : "추천을 불러오지 못했어요",
                              actionTitle: alert == .relogin ? "닫기" : "다시 시도") {
                        if alert == .relogin { session.dismissReloginBanner() } else { model.retry() }
                    }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
                LocateButton { Task { await location.locateMe() } }
            }
        }
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.bottom, sheetHeight + DesignTokens.Space.sm)
    }

    @ViewBuilder
    private func mapLayer(size: CGSize, sheetHeight: CGFloat, topInset: CGFloat) -> some View {
        if naver.showsMap {
            NaverMapView(
                items: model.clusteredItems, selected: model.selectedItem,
                bottomInset: Self.collapsedSheetHeight,
                coveredTop: topInset + Self.overlayHeight,
                // 내 위치 버튼 높이까지 가린 영역으로 친다 (고른 점이 버튼 밑에 숨지 않게)
                coveredBottom: sheetHeight + Self.locateButtonSize + DesignTokens.Space.sm,
                cameraRequest: model.cameraRequest, myLocation: model.myLocation,
                onIdle: { model.cameraIdle(bounds: $0, movedForSelection: $1) },
                onSelect: { id in
                    model.select(placeId: id)
                    withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) { expanded = true }
                },
                onClusterTap: { ids, zoom, maxZoom in
                    let action = model.clusterTapped(ids: ids, zoom: zoom, maxZoom: maxZoom)
                    if action == .showList {
                        withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) { expanded = true }
                    }
                    return action
                },
                onUserMove: { model.userMovedMap() })
                .ignoresSafeArea(edges: .top)
        } else {
            NoMapView(status: naver.status)
                .onAppear { loadFallback(size) }
                .onChange(of: size) { _, new in loadFallback(new) }
                .onChange(of: model.cameraRequest) { _, new in loadFallback(size, center: new?.center, zoom: new?.zoom) }
        }
    }

    /// 지도가 없어도 서울시청(또는 마지막 카메라 요청) 기준 경계로 목록이 동작한다.
    private func loadFallback(_ size: CGSize, center: Coordinate? = nil, zoom: Double? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let request = model.cameraRequest
        let bounds = boundsAround(center: center ?? request?.center ?? NaverMapView.seoulCityHall,
                                  zoom: zoom ?? request?.zoom ?? NaverMapView.startZoom,
                                  width: size.width, height: size.height - Self.collapsedSheetHeight)
        model.reload(bounds: bounds)
    }
}

private struct NoMapView: View {
    let status: NaverAuth.Status

    var body: some View {
        ZStack {
            DesignTokens.surfaceLow.ignoresSafeArea()
            VStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: "map").font(.largeTitle).foregroundStyle(DesignTokens.onSurfaceVariant)
                Text(title).font(.headline).foregroundStyle(DesignTokens.onSurface)
                Text("추천 목록은 서울시청 기준으로 보여 드려요").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
            }
            .padding(.bottom, MapScreen.collapsedSheetHeight)
        }
    }

    private var title: String {
        if case .failed(let code) = status { return "네이버 지도 인증에 실패했어요 (\(code))" }
        return "네이버 지도 키 없음"
    }
}

/// ① 검색과 정렬을 한 줄로: 흰 카드 하나에 왼쪽 검색, 오른쪽 정렬 토글.
/// 정렬 토글은 지금 보이는 추천 종류를 보여 준다. 비로그인이 `취향`을 누르면 로그인 화면이 열린다.
private struct SearchSortCard: View {
    let activeSort: MapModel.Chip
    let onSearch: () -> Void
    /// 비로그인일 때만 (로그인하면 지도로 돌아와 취향 추천을 부른다)
    let onTasteTap: (() -> Void)?

    var body: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Button(action: onSearch) {
                HStack(spacing: DesignTokens.Space.sm) {
                    Image(systemName: "magnifyingglass")
                    Text("주소, 역, 가게 검색").lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("주소, 역, 가게 검색")
            .accessibilityIdentifier("map.search")
            HStack(spacing: 2) {
                segment("취향", isActive: activeSort == .personalized, id: "map.sort.taste") { onTasteTap?() }
                segment("인기", isActive: activeSort == .popular, id: "map.sort.popular") {}
            }
            .padding(2)
            .background(DesignTokens.surfaceLow, in: Capsule())
        }
        .padding(.leading, DesignTokens.Space.md).padding(.trailing, DesignTokens.Space.sm)
        .frame(height: DesignTokens.Size.searchRow)
        .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
        .softShadow()
    }

    private func segment(_ title: String, isActive: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.rounded(.footnote))
                .foregroundStyle(isActive ? Color.white : DesignTokens.onSurfaceVariant)
                .padding(.horizontal, 12).frame(height: 32)
                .background(isActive ? DesignTokens.warmOrange : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint(onTasteTap != nil && id == "map.sort.taste" ? "로그인하면 내 취향으로 추천해요" : "")
    }
}

/// ② 업종 알약: 가로로 밀어 하나만 고른다. 이름 앞 그림 문자는 화면 읽기에서 읽지 않는다.
private struct CategoryRow: View {
    let selected: String?
    let onSelect: (String?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Space.sm) {
                item("전체", emoji: CategoryLabel.allEmoji, code: nil)
                ForEach(CategoryLabel.codes, id: \.self) { code in
                    item(CategoryLabel.label(for: code), emoji: CategoryLabel.emoji(for: code), code: code)
                }
            }
            .padding(.vertical, DesignTokens.Space.sm) // 그림자가 잘리지 않게
        }
        .contentMargins(.horizontal, DesignTokens.Space.md, for: .scrollContent)
        .frame(height: DesignTokens.Size.categoryPill)
    }

    private func item(_ title: String, emoji: String, code: String?) -> some View {
        let isSelected = selected == code
        return Button {
            // 고른 업종을 다시 누르면 모델이 전체로 돌린다. 이미 전체일 때 `전체`는 다시 부르지 않는다
            if code != nil || selected != nil { onSelect(code) }
        } label: {
            HStack(spacing: 4) {
                Text(emoji).accessibilityHidden(true)
                Text(title)
            }
            .font(.rounded(.footnote, weight: isSelected ? .bold : .semibold))
            .foregroundStyle(isSelected ? Color.white : DesignTokens.onSurface)
            .padding(.horizontal, 12).frame(height: DesignTokens.Size.categoryPill)
            .background(isSelected ? DesignTokens.warmOrange : DesignTokens.surfaceLowest, in: Capsule())
            .softShadow()
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(code == nil ? "전체 업종" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 지도 오른쪽 아래(시트 위) 내 위치 버튼
private struct LocateButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold)).foregroundStyle(DesignTokens.primary)
                .frame(width: MapScreen.locateButtonSize, height: MapScreen.locateButtonSize)
                .background(DesignTokens.surfaceLowest, in: Circle())
                .softShadow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("내 위치")
        .accessibilityIdentifier("map.locateMe")
    }
}

/// 지도 위에 잠깐 보이는 문구 ("리뷰를 남겼어요", "지금은 서울·경기·인천만 볼 수 있어요")
private struct Toast: View {
    let text: String
    let identifier: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
            .background(DesignTokens.onSurface.opacity(0.9), in: Capsule())
            .accessibilityIdentifier(identifier)
    }
}

/// ④ 알림 알약: 시트 바로 위. 크림 바탕에 진한 글씨, 오른쪽에 주황 글씨 버튼.
private struct AlertPill: View {
    let text: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
            Button(actionTitle, action: action)
                .font(.footnote.weight(.bold)).foregroundStyle(DesignTokens.warmOrange)
                .buttonStyle(.pressable)
        }
        .padding(.horizontal, DesignTokens.Space.md).frame(height: 40)
        .background(DesignTokens.surfaceLow, in: Capsule())
        .softShadow()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.alert")
    }
}
