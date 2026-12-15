import SwiftUI
import TastileCore
import UIKit

/// 지도 탭: 지도 홈 → 식당 상세 → 리뷰 쓰기 (같은 NavigationStack이라 뒤로 가면 지도·선택·시트 상태가 그대로다).
struct MapScreen: View {
    enum Route: Hashable {
        case detail(PlaceSummary)
        case review(PlaceSummary)
    }

    let model: MapModel
    let location: LocationModel
    let session: SessionModel
    let naver: NaverAuth
    let api: TastileAPI
    let bookmarks: BookmarkModel
    /// 로그인 화면을 띄운다 (닫히면 이 스택의 화면 그대로 돌아온다)
    let onLogin: () -> Void

    static let collapsedSheetHeight: CGFloat = 200
    /// 지도 위 검색창·칩·업종 줄이 가리는 높이 (상단 안전 영역 아래). 고른 핀을 이 아래로 옮긴다
    static let overlayHeight: CGFloat = 140
    @State private var expanded = false
    @State private var path: [Route] = []
    /// 검색 화면 (열 때마다 새 모델: 지난 검색어를 남기지 않는다)
    @State private var search: SearchModel?

    var body: some View {
        NavigationStack(path: $path) {
            home
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .detail(let place):
                        PlaceDetailScreen(place: place, api: api, showsMap: naver.showsMap, bookmarks: bookmarks, onLogin: onLogin) {
                            writeReview(place)
                        }
                    case .review(let place):
                        ReviewWriteScreen(model: ReviewModel(place: place, api: api, session: session,
                                                             onReviewed: { [model] in model.reviewed() })) { outcome in
                            switch outcome {
                            case .reviewed: path = []
                            case .loginRequired: onLogin()
                            }
                        }
                    }
                }
        }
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
                    SearchBar { search = SearchModel(api: api) }
                    ChipRow(active: model.activeChip, onTasteTap: model.tasteChipNeedsLogin ? onLogin : nil)
                    CategoryRow(selected: model.selectedCategory) { model.selectCategory($0) }
                        .padding(.horizontal, -DesignTokens.Space.md)
                    banners
                    Spacer()
                }
                .padding(.horizontal, DesignTokens.Space.md)
                .padding(.top, DesignTokens.Space.sm)
                LocateButton { Task { await location.locateMe() } }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, DesignTokens.Space.md)
                    .padding(.bottom, sheetHeight + DesignTokens.Space.sm)
                if let notice = location.notice {
                    Toast(text: notice, identifier: "map.notice")
                        .padding(.bottom, sheetHeight + DesignTokens.Space.sm + 52)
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
                        .padding(.bottom, sheetHeight + DesignTokens.Space.sm)
                        .transition(.opacity)
                        .task {
                            // 화면 전환으로 작업이 취소되면 닫지 않는다 (지도로 돌아오면 다시 2초)
                            do {
                                try await Task.sleep(for: .seconds(2))
                                model.dismissToast()
                            } catch {}
                        }
                }
                PlaceSheet(model: model, bookmarks: bookmarks, expanded: $expanded, height: sheetHeight, onOpen: { item in
                    model.select(placeId: item.id)
                    path.append(.detail(item))
                }, onLogin: onLogin)
            }
            .animation(.easeOut(duration: DesignTokens.Motion.fast), value: model.toast)
            .animation(.easeOut(duration: DesignTokens.Motion.fast), value: location.notice)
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
        // 로그인·로그아웃·토큰 변경 뒤 새 상태로 다시 불러온다 (탭이 가려져 있어도)
        // 탭이 가려져 있을 때는 onChange가 오지 않을 수 있어 지도 탭으로 돌아올 때도 확인한다
        .onChange(of: session.revision) { model.reloadIfSessionChanged() }
        // 즐겨찾기를 바꾼 뒤 지도로 돌아오면(상세에서 뒤로, 다른 탭에서) 다시 부른다 (place-bookmarks.md)
        .onAppear {
            model.reloadIfSessionChanged()
            model.reloadIfStale()
        }
    }

    @ViewBuilder
    private func mapLayer(size: CGSize, sheetHeight: CGFloat, topInset: CGFloat) -> some View {
        if naver.showsMap {
            NaverMapView(
                items: model.clusteredItems, selected: model.selectedItem,
                bottomInset: Self.collapsedSheetHeight,
                coveredTop: topInset + Self.overlayHeight, coveredBottom: sheetHeight,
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

    @ViewBuilder
    private var banners: some View {
        if model.loadFailed {
            Banner(text: "추천을 불러오지 못했어요", actionTitle: "다시 시도") { model.retry() }
        }
        if session.reloginRequired {
            Banner(text: "다시 로그인해 주세요", actionTitle: "닫기") { session.dismissReloginBanner() }
        }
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

private struct ChipRow: View {
    let active: MapModel.Chip?
    /// 비로그인일 때만: `내 취향 추천`을 누르면 로그인 화면 (로그인하면 지도로 돌아와 취향 추천을 부른다)
    let onTasteTap: (() -> Void)?

    var body: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            if let onTasteTap {
                // 누르는 영역만 44pt 로 넓히고 줄 높이는 그대로 둔다 (로그인 여부로 지도 위 높이가 바뀌지 않게)
                Button(action: onTasteTap) {
                    chip("내 취향 추천", isActive: false)
                        .padding(.vertical, 10).contentShape(Rectangle()).padding(.vertical, -10)
                }
                    .buttonStyle(.plain)
                    .accessibilityHint("로그인하면 내 취향으로 추천해요")
                    .accessibilityIdentifier("map.chip.taste")
            } else {
                chip("내 취향 추천", isActive: active == .personalized)
            }
            chip("인기순", isActive: active == .popular)
            Spacer()
        }
    }

    /// 표시 전용(비로그인의 `내 취향 추천`만 버튼). 지도 위를 덜 가리게 작게 둔다.
    private func chip(_ title: String, isActive: Bool) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, DesignTokens.Space.xs)
            .foregroundStyle(isActive ? Color.white : DesignTokens.onSurfaceVariant)
            .background(isActive ? DesignTokens.warmOrange : DesignTokens.surfaceLowest, in: Capsule())
            .shadow(color: DesignTokens.onSurface.opacity(0.10), radius: 8, y: 4)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// 업종 줄: 가로로 밀어 하나만 고른다. 위 표시 칩(캡슐, 눌러도 아무 일 없음)과 달리 테두리 있는 버튼이다.
private struct CategoryRow: View {
    let selected: String?
    let onSelect: (String?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Space.sm) {
                item("전체", code: nil)
                ForEach(CategoryLabel.codes, id: \.self) { code in
                    item(CategoryLabel.label(for: code), code: code)
                }
            }
        }
        .contentMargins(.horizontal, DesignTokens.Space.md, for: .scrollContent)
    }

    private func item(_ title: String, code: String?) -> some View {
        let isSelected = selected == code
        return Button {
            // 고른 업종을 다시 누르면 모델이 전체로 돌린다. 이미 전체일 때 `전체`는 다시 부르지 않는다
            if code != nil || selected != nil { onSelect(code) }
        } label: {
            Text(title)
                .font(.footnote.weight(isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? Color.white : DesignTokens.onSurface)
                .padding(.horizontal, 14).frame(height: 32)
                .background(isSelected ? DesignTokens.onSurface : DesignTokens.surfaceLowest,
                            in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                    .stroke(isSelected ? Color.clear : DesignTokens.outlineVariant, lineWidth: 1))
                // 보이는 높이는 32pt, 탭 영역은 44pt
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(code == nil ? "전체 업종" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 지도 맨 위 검색창 모양의 버튼: 누르면 검색 화면이 열린다.
private struct SearchBar: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: "magnifyingglass").foregroundStyle(DesignTokens.onSurfaceVariant)
                Text("주소, 역, 가게 검색").foregroundStyle(DesignTokens.onSurfaceVariant)
                Spacer()
            }
            .font(.subheadline)
            .padding(.horizontal, DesignTokens.Space.md).frame(height: 44)
            .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            .shadow(color: DesignTokens.onSurface.opacity(0.10), radius: 8, y: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("주소, 역, 가게 검색")
        .accessibilityIdentifier("map.search")
    }
}

/// 지도 오른쪽 아래(시트 위) 내 위치 버튼
private struct LocateButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold)).foregroundStyle(DesignTokens.primary)
                .frame(width: 44, height: 44)
                .background(DesignTokens.surfaceLowest, in: Circle())
                .shadow(color: DesignTokens.onSurface.opacity(0.15), radius: 8, y: 4)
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

private struct Banner: View {
    let text: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(text).font(.subheadline).foregroundStyle(DesignTokens.onSurface)
            Spacer()
            Button(actionTitle, action: action).font(.subheadline.weight(.semibold)).tint(DesignTokens.primary)
        }
        .padding(DesignTokens.Space.md)
        .background(DesignTokens.errorContainer, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
    }
}
