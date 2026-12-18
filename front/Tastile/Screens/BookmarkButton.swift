import SwiftUI
import TastileCore

/// 하트 버튼 (place-bookmarks.md "화면"). 누르면 바로 채워지고 서버에 저장한다. 비로그인이면 로그인 화면.
/// 실패 문구("저장하지 못했어요")는 탭 화면 위의 공통 토스트(`BookmarkToast`)가 보여 준다.
struct BookmarkButton: View {
    let place: PlaceSummary
    let bookmarks: BookmarkModel
    let onLogin: () -> Void
    var size: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 하트를 켤 때마다 올라가 한 번 통통 튄다
    @State private var bounce = 0

    var body: some View {
        let saved = bookmarks.isSaved(place.id)
        Button {
            Task {
                if await bookmarks.toggle(place) == .loginRequired { onLogin() }
            }
        } label: {
            Image(systemName: saved ? "heart.fill" : "heart")
                .font(.title3.weight(.semibold))
                .foregroundStyle(saved ? DesignTokens.warmOrange : DesignTokens.onSurfaceVariant)
                .symbolEffect(.bounce, value: bounce)
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .onChange(of: saved) { _, isSaved in
            if isSaved && !reduceMotion { bounce += 1 }
        }
        .accessibilityLabel(saved ? "저장 해제" : "저장")
        .accessibilityAddTraits(saved ? .isSelected : [])
        .accessibilityIdentifier("bookmark.\(place.id)")
    }
}

/// 즐겨찾기 저장·해제 실패 문구. 2초 뒤 사라진다.
struct BookmarkToast: View {
    let bookmarks: BookmarkModel

    var body: some View {
        if let message = bookmarks.message {
            Text(message)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, DesignTokens.Space.md).padding(.vertical, DesignTokens.Space.sm + 2)
                .background(DesignTokens.onSurface.opacity(0.9), in: Capsule())
                .accessibilityIdentifier("bookmark.toast")
                .transition(.opacity)
                .task(id: message) {
                    do {
                        try await Task.sleep(for: .seconds(2))
                        bookmarks.dismissMessage()
                    } catch {}
                }
        }
    }
}
