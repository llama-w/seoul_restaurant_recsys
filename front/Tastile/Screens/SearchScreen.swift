import SwiftUI
import TastileCore

/// 주소·역·가게 검색 화면. 입력을 멈추면 300ms 뒤 검색하고(모델), 결과를 누르면 `onSelect`로 넘기고 닫힌다.
struct SearchScreen: View {
    let model: SearchModel
    /// 입력칸 안내와 입력 전 문구 (일기용 가게 찾기는 가게 이름만 말한다)
    var prompt = "주소, 역, 가게 이름"
    var hint = "주소, 역, 가게 이름으로 찾아요"
    let onSelect: (SearchItem) -> Void
    let onClose: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.Space.sm) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                        .frame(width: DesignTokens.Size.searchRow, height: DesignTokens.Size.searchRow)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(DesignTokens.onSurface)
                .accessibilityLabel("닫기")
                .accessibilityIdentifier("search.close")
                HStack(spacing: DesignTokens.Space.sm) {
                    Image(systemName: "magnifyingglass").foregroundStyle(DesignTokens.onSurfaceVariant)
                        .accessibilityHidden(true)
                    TextField(prompt, text: $text)
                        .focused($focused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("search.field")
                }
                .padding(.horizontal, DesignTokens.Space.md)
                .frame(height: DesignTokens.Size.searchRow)
                .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
                .softShadow()
            }
            .padding(.horizontal, DesignTokens.Space.sm)
            .padding(.vertical, DesignTokens.Space.sm)
            content
            Spacer(minLength: 0)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .onChange(of: text) { _, new in model.update(query: new) }
        .onAppear { focused = true }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(hint)
                .font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                .padding(.top, DesignTokens.Space.lg)
        case .loading:
            ProgressView().padding(.top, DesignTokens.Space.lg)
        case .empty:
            VStack(spacing: DesignTokens.Space.sm) {
                Text(CategoryLabel.allEmoji).font(.system(size: DesignTokens.Size.bigEmoji)).accessibilityHidden(true)
                Text(SearchModel.State.empty.message ?? "")
                    .font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .accessibilityIdentifier("search.empty")
            }
            .padding(.top, DesignTokens.Space.lg)
        case .failed:
            VStack(spacing: DesignTokens.Space.sm) {
                Text(SearchModel.State.failed.message ?? "")
                    .font(.rounded(.subheadline, weight: .semibold)).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityIdentifier("search.failed")
                Button("다시 시도") { model.retry() }
                    .buttonStyle(.secondaryAction)
                    .padding(.horizontal, DesignTokens.Space.lg)
                    .accessibilityIdentifier("search.retry")
            }
            .padding(.top, DesignTokens.Space.lg)
        case .results(let items):
            ScrollView {
                LazyVStack(spacing: DesignTokens.Space.sm) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Button { onSelect(item) } label: { SearchRow(item: item) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("search.result.\(index)")
                    }
                }
                .padding(DesignTokens.Space.md)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

/// 결과 줄: 흰 카드. 가게는 업종 그림 원, 장소(역·동·주소)는 📍 원
private struct SearchRow: View {
    let item: SearchItem

    var body: some View {
        HStack(spacing: DesignTokens.Space.md) {
            EmojiBadge(emoji: emoji)
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(item.title).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface).lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Size.rowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whiteCard()
        .contentShape(Rectangle())
    }

    private var emoji: String {
        guard case .place = item.type else { return "📍" }
        return CategoryLabel.emoji(for: item.place?.category ?? "ETC")
    }
}
