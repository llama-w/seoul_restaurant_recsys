import SwiftUI
import TastileCore

/// 주소·역·가게 검색 화면. 입력을 멈추면 300ms 뒤 검색하고(모델), 결과를 누르면 `onSelect`로 넘기고 닫힌다.
struct SearchScreen: View {
    let model: SearchModel
    let onSelect: (SearchItem) -> Void
    let onClose: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.Space.sm) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .foregroundStyle(DesignTokens.onSurface)
                .accessibilityLabel("닫기")
                .accessibilityIdentifier("search.close")
                TextField("주소, 역, 가게 이름", text: $text)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, DesignTokens.Space.md).frame(height: 44)
                    .background(DesignTokens.surfaceLow, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                    .accessibilityIdentifier("search.field")
            }
            .padding(.horizontal, DesignTokens.Space.sm)
            .padding(.vertical, DesignTokens.Space.sm)
            Divider()
            content
            Spacer(minLength: 0)
        }
        .background(DesignTokens.background)
        .onChange(of: text) { _, new in model.update(query: new) }
        .onAppear { focused = true }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text("주소, 역, 가게 이름으로 찾아요")
                .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                .padding(.top, DesignTokens.Space.lg)
        case .loading:
            ProgressView().padding(.top, DesignTokens.Space.lg)
        case .empty:
            Text(SearchModel.State.empty.message ?? "")
                .font(.subheadline).foregroundStyle(DesignTokens.onSurfaceVariant)
                .padding(.top, DesignTokens.Space.lg)
                .accessibilityIdentifier("search.empty")
        case .failed:
            VStack(spacing: DesignTokens.Space.sm) {
                Text(SearchModel.State.failed.message ?? "")
                    .font(.subheadline).foregroundStyle(DesignTokens.onSurface)
                    .accessibilityIdentifier("search.failed")
                Button("다시 시도") { model.retry() }
                    .font(.subheadline.weight(.semibold)).tint(DesignTokens.primary)
                    .accessibilityIdentifier("search.retry")
            }
            .padding(.top, DesignTokens.Space.lg)
        case .results(let items):
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Button { onSelect(item) } label: { SearchRow(item: item) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("search.result.\(index)")
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

private struct SearchRow: View {
    let item: SearchItem

    var body: some View {
        HStack(spacing: DesignTokens.Space.md) {
            Image(systemName: icon)
                .font(.body).foregroundStyle(DesignTokens.warmOrange)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body.weight(.medium)).foregroundStyle(DesignTokens.onSurface)
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                }
            }
            Spacer()
        }
        .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 4)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch item.type {
        case .station: "tram.fill"
        case .area: "map"
        case .address: "mappin.and.ellipse"
        case .place: "fork.knife"
        case .unknown: "magnifyingglass"
        }
    }
}
