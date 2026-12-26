import SwiftUI
import TastileCore

/// 일기장 맨 위 "나의 서울 정복" 판 (front-trip-look.md 3절). 숫자 줄과 25개 구 경계 그림. 구를 누르면 그 구의 다녀온 가게 시트
struct ConquestBoardView: View {
    let model: MyReviewsModel
    /// 시트에서 가게를 고르면 (그 가게의 내 일기 화면으로 간다)
    let onOpenPlace: (PlaceSummary) -> Void

    private static let shapes = SeoulBoundaries.load()
    @State private var opened: District?
    @State private var notVisited: String?

    struct District: Identifiable { let name: String; var id: String { name } }

    var body: some View {
        let board = SeoulConquest.board(model.visited)
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text("나의 서울 정복").font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let count = model.placeCount {
                    let level = TasteLevel.level(reviewCount: count)
                    Text("Lv.\(level.number) \(level.emoji)")
                        .font(.rounded(.caption, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                        .accessibilityIdentifier("diary.board.level")
                }
            }
            HStack(spacing: 6) {
                Text("다녀온 곳 \(model.placeCountText)곳")
                Text("·")
                Text("일기 \(model.diaryCount.map(String.init) ?? "-")편")
                Text("·")
                Text("정복 \(board.conquered)/25구").foregroundStyle(DesignTokens.onSurface)
            }
            .font(.rounded(.footnote, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
            GeometryReader { geo in
                map(board, size: geo.size)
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
        .sheet(item: $opened) { district in
            DistrictPlacesSheet(name: district.name, visits: board.visits[district.name] ?? 0,
                                places: board.places(in: district.name)) { place in
                opened = nil
                onOpenPlace(place)
            }
        }
    }

    private func map(_ board: ConquestBoard, size: CGSize) -> some View {
        let projected = SeoulBoundaries.project(Self.shapes, width: size.width, height: size.height)
        return ZStack {
            ForEach(Self.shapes, id: \.name) { shape in
                let path = Self.path(projected[shape.name] ?? [])
                let level = board.level(shape.name)
                let count = board.visits[shape.name] ?? 0
                ZStack {
                    path.fill(DesignTokens.conquest(level))
                    path.stroke(DesignTokens.surfaceLowest, lineWidth: 1)
                }
                .contentShape(path)
                .onTapGesture { tap(shape.name, count: count) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(shape.name) \(count)번")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("diary.board.gu.\(shape.name)")
                .accessibilityAction { tap(shape.name, count: count) }
            }
        }
    }

    private func tap(_ name: String, count: Int) {
        guard count > 0 else {
            notVisited = name
            Task {
                try? await Task.sleep(for: .seconds(2))
                if notVisited == name { notVisited = nil }
            }
            return
        }
        notVisited = nil
        opened = District(name: name)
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

/// 구를 누르면 열리는 시트: `마포구 · 3번`과 그 구의 다녀온 가게 (최근 방문순)
private struct DistrictPlacesSheet: View {
    let name: String
    let visits: Int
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
            .navigationTitle("\(name) · \(visits)번")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diary.board.sheet")
        .presentationDetents([.medium, .large])
    }
}
