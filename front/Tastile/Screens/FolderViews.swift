import SwiftUI
import TastileCore

/// 내 기록의 `📁 내 폴더` 가로 카드 줄 (place-bookmark-folders.md "앱"). 맨 앞은 `저장한 맛집 전체`.
struct FolderRow: View {
    let folders: [BookmarkFolder]
    let savedCount: Int
    let onAll: () -> Void
    let onOpen: (BookmarkFolder) -> Void
    /// 큰 글꼴에서 카드도 함께 넓어진다
    @ScaledMetric private var width = DesignTokens.Size.folderCard

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Space.sm) {
                card("💛", "저장한 맛집 전체", count: savedCount, id: "folders.all", action: onAll)
                ForEach(folders) { folder in
                    card(folder.emoji, folder.name, count: folder.placeCount, categories: folder.categories,
                         visibility: folder.visibility, id: "folders.card.\(folder.id)") { onOpen(folder) }
                }
            }
            .fixedSize(horizontal: false, vertical: true) // 카드 높이를 가장 큰 것에 맞춘다
            .padding(.vertical, DesignTokens.Space.sm) // 그림자가 잘리지 않게
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folders.row")
    }

    private func card(_ emoji: String, _ name: String, count: Int, categories: [String] = [],
                      visibility: FolderVisibility? = nil, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(emoji).font(.title2).accessibilityHidden(true)
                Text(name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface)
                Text("맛집 \(count)곳").font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                Spacer(minLength: 0)
                if !categories.isEmpty {
                    Text(categories.map(CategoryLabel.emoji(for:)).joined()).font(.footnote).accessibilityHidden(true)
                }
                if visibility == .public {
                    Text("🌏 공개").font(.footnote).foregroundStyle(DesignTokens.primary)
                } else if visibility == .private {
                    Text("🔒").font(.footnote).accessibilityLabel("비공개")
                }
            }
            .multilineTextAlignment(.leading)
            .padding(DesignTokens.Space.md)
            .frame(width: width, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .whiteCard(radius: DesignTokens.Radius.panel)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }
}

/// 가게 카드의 `…`: 공유
struct PlaceMenu: View {
    let place: PlaceSummary

    var body: some View {
        Menu {
            ShareLink(item: ShareText.place(place)) { Label("공유", systemImage: "square.and.arrow.up") }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(DesignTokens.onSurfaceVariant)
                .frame(width: DesignTokens.Size.selectablePill, height: DesignTokens.Size.selectablePill)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("더 보기")
        .accessibilityIdentifier("place.menu.\(place.id)")
    }
}

/// 폴더 화면: 제목(그림 + 이름 + 공개 표시), 가게 카드, 오른쪽 위 `공유`·`…`
struct FolderScreen: View {
    let folderId: Int
    let model: FolderModel
    let onSelectPlace: (PlaceSummary) -> Void
    let onDeleted: () -> Void

    @State private var editing = false
    @State private var confirmsDelete = false

    var body: some View {
        let folder = model.folder(folderId)
        let places = model.places[folderId]
        ScrollView {
            LazyVStack(spacing: DesignTokens.Space.sm) {
                if let folder { header(folder) }
                if let message = model.message { ErrorText(message: message) }
                if let places {
                    if places.isEmpty {
                        EmptyState(emoji: "📁", text: "아직 넣은 가게가 없어요", id: "folder.empty") { EmptyView() }
                    }
                    ForEach(places) { place in card(place) }
                } else if model.failedPlaces.contains(folderId) {
                    EmptyState(emoji: "📁", text: "리스트를 불러오지 못했어요", id: "folder.failed") {
                        Button("다시 시도") { Task { await model.loadPlaces(folderId: folderId) } }
                            .buttonStyle(.secondaryAction)
                    }
                } else {
                    ProgressView().padding(DesignTokens.Space.lg)
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .refreshable { await model.loadPlaces(folderId: folderId) }
        .task { await model.loadPlaces(folderId: folderId) }
        .onDisappear { model.dismissMessage() }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle(folder.map { "\($0.emoji) \($0.name)" } ?? "리스트")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            // 제목은 리스트 이름이다. 누르면 이름 바꾸기 (front-visit-diary.md 2-3)
            if let folder {
                ToolbarItem(placement: .principal) {
                    Button { editing = true } label: {
                        Text("\(folder.emoji) \(folder.name)")
                            .font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                    }
                    .accessibilityHint("이름 바꾸기")
                    .accessibilityIdentifier("folder.title")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let folder, let places {
                    ShareLink(item: ShareText.folder(folder, places: places)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("공유")
                        .accessibilityIdentifier("folder.share")
                }
                Menu {
                    Button("이름 바꾸기") { editing = true }
                    Button("지우기", role: .destructive) { confirmsDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("더 보기")
                .accessibilityIdentifier("folder.menu")
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                FolderForm(model: model, folder: folder) { editing = false }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("닫기") { editing = false } }
                    }
            }
        }
        .confirmationDialog("리스트를 지울까요? 저장한 가게는 남아요", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("리스트 지우기", role: .destructive) {
                Task { if await model.delete(id: folderId) { onDeleted() } }
            }
        }
    }

    private func header(_ folder: BookmarkFolder) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            Text("\(folder.emoji) \(folder.name)").font(.rounded(.title2)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityAddTraits(.isHeader)
            Text(folder.visibility == .public ? "🌏 공개" : "🔒 비공개")
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ place: PlaceSummary) -> some View {
        HStack(spacing: 0) {
            Button { onSelectPlace(place) } label: { PlaceRow(item: place) }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("folder.place.\(place.id)")
            PlaceMenu(place: place).padding(.trailing, DesignTokens.Space.sm)
        }
        .whiteCard()
    }
}

/// 저장·폴더 실패 문구
struct ErrorText: View {
    let message: String

    var body: some View {
        Text(message).font(.footnote.weight(.semibold)).foregroundStyle(DesignTokens.error)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("folder.error")
    }
}
