import SwiftUI
import TastileCore

/// 일기장 맨 위 "나의 서울 정복" 판 (front-trip-look.md 3절, front-conquest-dong.md 3절).
/// 서울 판: 25개 구를 진한 정도로. 다녀온 구를 누르면 구 판: 그 구의 동 경계와 다녀온 가게 점. 동을 누르면 그 동의 가게 시트
struct ConquestBoardView: View {
    let model: MyReviewsModel
    /// 시트에서 가게를 고르면 (그 가게의 내 일기 화면으로 간다)
    let onOpenPlace: (PlaceSummary) -> Void

    private static let guShapes = SeoulBoundaries.load()
    private static let dongs = SeoulDongs.load()
    /// 구 판이면 그 구 이름. 일기장 탭 안에서만 기억한다
    @State private var gu: String?
    @State private var opened: Dong?
    @State private var notVisited: String?

    struct Dong: Identifiable { let gu: String; let name: String; var id: String { gu + name } }

    var body: some View {
        let board = SeoulConquest.board(model.visited, dongs: Self.dongs)
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                if gu == nil {
                    Text("나의 서울 정복").font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Button { show(nil) } label: {
                        Text("‹ 서울").font(.rounded(.headline)).foregroundStyle(DesignTokens.primary)
                    }
                    .accessibilityLabel("서울 전체로")
                    .accessibilityIdentifier("diary.board.back")
                }
                Spacer()
                if let count = model.placeCount {
                    let level = TasteLevel.level(reviewCount: count)
                    Text("Lv.\(level.number) \(level.emoji)")
                        .font(.rounded(.caption, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .accessibilityIdentifier("diary.board.level")
                }
            }
            summary(board)
                .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
            GeometryReader { geo in
                ZStack {
                    if let gu {
                        guMap(board, gu: gu, size: geo.size).transition(.opacity)
                    } else {
                        seoulMap(board, size: geo.size).transition(.opacity)
                    }
                }
            }
            .frame(height: DesignTokens.Size.conquestMap)
            Text(notVisited.map { "\($0) · 아직 안 가 봤어요" } ?? " ")
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityHidden(notVisited == nil)
        }
        .padding(DesignTokens.Space.md)
        .whiteCard(radius: DesignTokens.Radius.panel)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diary.board")
        .sheet(item: $opened) { dong in
            let places = board.places(inDong: dong.name, gu: dong.gu)
            PlacesSheet(title: "\(dong.name) · \(places.count)곳", places: places) { place in
                opened = nil
                onOpenPlace(place)
            }
        }
    }

    @ViewBuilder private func summary(_ board: ConquestBoard) -> some View {
        if let gu {
            Text("\(gu) · 다녀온 곳 \(board.places(in: gu).count)곳 · 정복 \(board.conqueredDongs(in: gu))/\(Self.dongs.dongs(in: gu).count)동")
                .accessibilityIdentifier("diary.board.gu.summary")
        } else {
            HStack(spacing: 6) {
                Text("다녀온 곳 \(model.placeCountText)곳")
                Text("·")
                Text("일기 \(model.diaryCount.map(String.init) ?? "-")편")
                Text("·")
                Text("정복 \(board.conquered)/25구").foregroundStyle(DesignTokens.onSurface)
            }
        }
    }

    private func show(_ name: String?) {
        notVisited = nil
        withAnimation(.easeInOut(duration: 0.25)) { gu = name }
    }

    private func seoulMap(_ board: ConquestBoard, size: CGSize) -> some View {
        let projected = SeoulBoundaries.project(Self.guShapes, width: size.width, height: size.height)
        return ZStack {
            ForEach(Self.guShapes, id: \.name) { shape in
                let count = board.visits[shape.name] ?? 0
                region(Self.path(projected[shape.name] ?? []), level: board.level(shape.name),
                       label: "\(shape.name) \(count)번", id: "diary.board.gu.\(shape.name)") {
                    if count > 0 { show(shape.name) } else { flash(shape.name) }
                }
            }
        }
    }

    private func guMap(_ board: ConquestBoard, gu: String, size: CGSize) -> some View {
        let dongs = Self.dongs.dongs(in: gu)
        let frame = GeoFrame(rings: dongs.flatMap(\.rings), width: size.width, height: size.height)
        let visits = board.dongVisits(in: gu)
        return ZStack {
            if let frame {
                ForEach(dongs, id: \.name) { dong in
                    let count = visits[dong.name] ?? 0
                    region(Self.path(dong.rings.map { $0.map(frame.point) }), level: board.dongLevel(dong.name, in: gu),
                           label: "\(dong.name) \(count)번", id: "diary.board.dong.\(dong.name)") {
                        if count > 0 { opened = Dong(gu: gu, name: dong.name) } else { flash(dong.name) }
                    }
                }
                ForEach(board.places(in: gu)) { item in
                    let p = frame.point(Coordinate(lat: item.place.lat, lng: item.place.lng))
                    Circle().fill(DesignTokens.warmOrange)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                        .position(x: p.x, y: p.y)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// 구나 동 하나: 진한 정도로 칠하고, 누르면 `onTap`. 읽기 프로그램은 `연남동 3번`
    private func region(_ path: Path, level: ConquestLevel, label: String, id: String, onTap: @escaping () -> Void) -> some View {
        ZStack {
            path.fill(DesignTokens.conquest(level))
            path.stroke(DesignTokens.surfaceLowest, lineWidth: 1)
        }
        .contentShape(path)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
        .accessibilityAction { onTap() }
    }

    private func flash(_ name: String) {
        notVisited = name
        Task {
            try? await Task.sleep(for: .seconds(2))
            if notVisited == name { notVisited = nil }
        }
    }

    private static func path(_ rings: [[(x: Double, y: Double)]]) -> Path {
        var path = Path()
        for ring in rings {
            guard let first = ring.first else { continue }
            path.move(to: CGPoint(x: first.x, y: first.y))
            for p in ring.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: p.y)) }
            path.closeSubpath()
        }
        return path
    }
}

/// 동을 누르면 열리는 시트: `연남동 · 3곳`과 그 동의 다녀온 가게 (최근 방문순)
private struct PlacesSheet: View {
    let title: String
    let places: [VisitedPlace]
    let onOpen: (PlaceSummary) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Space.sm) {
                    ForEach(places) { item in
                        Button { onOpen(item.place) } label: {
                            HStack(spacing: DesignTokens.Space.md) {
                                CategoryTileView(category: item.place.category)
                                Text(item.place.name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                                Spacer(minLength: 0)
                                Text("\(item.visitCount)번").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                            }
                            .padding(DesignTokens.Space.sm)
                            .whiteCard()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("diary.board.place.\(item.place.id)")
                    }
                }
                .padding(DesignTokens.Space.md)
            }
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diary.board.sheet")
        .presentationDetents([.medium, .large])
    }
}
