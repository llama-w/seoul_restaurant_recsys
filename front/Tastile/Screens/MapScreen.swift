import SwiftUI
import TastileCore

struct MapScreen: View {
    let model: MapModel
    let session: SessionModel
    let naver: NaverAuth

    static let collapsedSheetHeight: CGFloat = 200
    #if DEBUG
    // 캡처용: `simctl launch ... -tastile.sheetExpanded YES`
    @State private var expanded = UserDefaults.standard.bool(forKey: "tastile.sheetExpanded")
    #else
    @State private var expanded = false
    #endif

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                mapLayer(size: geo.size)
                VStack(spacing: DesignTokens.Space.sm) {
                    ChipRow(active: model.activeChip)
                    CategoryRow(selected: model.selectedCategory) { model.selectCategory($0) }
                        .padding(.horizontal, -DesignTokens.Space.md)
                    banners
                    Spacer()
                }
                .padding(.horizontal, DesignTokens.Space.md)
                .padding(.top, DesignTokens.Space.sm)
                PlaceSheet(model: model, expanded: $expanded,
                           height: expanded ? geo.size.height * 0.62 : Self.collapsedSheetHeight)
            }
        }
        // 로그인·로그아웃·토큰 변경 뒤 새 상태로 다시 불러온다 (탭이 가려져 있어도)
        // 탭이 가려져 있을 때는 onChange가 오지 않을 수 있어 지도 탭으로 돌아올 때도 확인한다
        .onChange(of: session.revision) { model.reloadIfSessionChanged() }
        .onAppear { model.reloadIfSessionChanged() }
    }

    @ViewBuilder
    private func mapLayer(size: CGSize) -> some View {
        if naver.showsMap {
            NaverMapView(
                items: model.items, selectedId: model.selectedPlaceId,
                bottomInset: Self.collapsedSheetHeight,
                onIdle: { model.cameraIdle(bounds: $0) },
                onSelect: { id in
                    model.select(placeId: id)
                    withAnimation(.easeOut(duration: DesignTokens.Motion.sheet)) { expanded = true }
                })
                .ignoresSafeArea(edges: .top)
        } else {
            NoMapView(status: naver.status)
                .onAppear { loadFallback(size) }
                .onChange(of: size) { _, new in loadFallback(new) }
        }
    }

    /// 지도가 없어도 서울시청 기준 기본 경계로 목록이 동작한다.
    private func loadFallback(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let bounds = boundsAround(center: NaverMapView.seoulCityHall, zoom: NaverMapView.startZoom,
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

    var body: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            chip("내 취향 추천", isActive: active == .personalized)
            chip("인기순", isActive: active == .popular)
            Spacer()
        }
    }

    /// 표시 전용: 눌러도 아무 일 없다 (버튼이 아니다).
    private func chip(_ title: String, isActive: Bool) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm)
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
