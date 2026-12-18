import SwiftUI
import TastileCore

/// 리뷰 쓰기: 음식 별점(1~5, 3점에서 시작) + 선택 버튼(0~5개, place-review-tags.md) + 선택 본문.
/// 별점마다 추천에 생기는 일을 보여 주고, 5점은 등록 전에 한 번 묻는다 (front-map-dots.md "별점 기본 3점").
struct ReviewWriteScreen: View {
    @State private var model: ReviewModel
    @State private var showsContent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 별을 누를 때마다 올라가 고른 별이 한 번 통 튄다
    @State private var starBounce = 0
    /// 등록됨 → 지도로, 로그인 필요 → 로그인 화면
    let onOutcome: (ReviewModel.Outcome) -> Void

    init(model: ReviewModel, onOutcome: @escaping (ReviewModel.Outcome) -> Void) {
        _model = State(initialValue: model)
        self.onOutcome = onOutcome
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                header
                ratingCard
                tagsCard
                contentSection
                Text("작성자는 표시되지 않아요")
                    .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    .accessibilityIdentifier("review.anonymousNote")
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(DesignTokens.error)
                        .accessibilityIdentifier("review.message")
                }
                submitButton
            }
            .padding(DesignTokens.Space.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("리뷰 쓰기")
        .navigationBarTitleDisplayMode(.inline)
        // 화면이 길어 탭 막대가 등록 버튼을 가린다. 쓰는 동안만 숨기고 뒤로 가면 다시 보인다 (place-review-tags.md)
        .toolbar(.hidden, for: .tabBar)
        .alert(ReviewModel.fiveStarTitle, isPresented: Binding(
            get: { model.asksFiveStars }, set: { if !$0 { model.keepEditing() } })
        ) {
            Button(ReviewModel.fiveStarConfirm) {
                Task {
                    if let outcome = await model.confirmFiveStars() { onOutcome(outcome) }
                }
            }
            Button(ReviewModel.fiveStarCancel, role: .cancel) { model.keepEditing() }
        } message: {
            Text(ReviewModel.fiveStarMessage)
        }
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Space.md) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(model.place.name).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                Text(subtitle).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant).lineLimit(1)
            }
            Spacer()
        }
        .modifier(Panel())
    }

    private var subtitle: String {
        let category = CategoryLabel.label(for: model.place.category)
        guard let address = model.place.roadAddress else { return category }
        return "\(category) · \(address)"
    }

    private var ratingCard: some View {
        VStack(spacing: DesignTokens.Space.sm) {
            Text(ReviewModel.ratingTitle).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("review.title")
            Text(caption)
                .font(.rounded(.title3)).foregroundStyle(model.rating == nil ? DesignTokens.onSurfaceVariant : DesignTokens.primary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("review.caption")
            Text(ReviewModel.ratingHint)
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("review.hint")
            HStack(spacing: DesignTokens.Space.xs) {
                ForEach(1...5, id: \.self) { value in
                    let on = value <= (model.rating ?? 0)
                    Button {
                        model.rating = value
                        if !reduceMotion { starBounce += 1 }
                    } label: {
                        Image(systemName: on ? "star.fill" : "star")
                            .font(.system(size: DesignTokens.Size.reviewStarFont))
                            .foregroundStyle(on ? DesignTokens.warmOrange : DesignTokens.outlineVariant)
                            .symbolEffect(.bounce, value: on ? starBounce : 0)
                            .frame(width: DesignTokens.Size.reviewStar, height: DesignTokens.Size.reviewStar)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(value)점")
                    .accessibilityIdentifier("review.star.\(value)")
                    .accessibilityAddTraits(model.rating == value ? .isSelected : [])
                }
            }
            if let guide = ReviewModel.guide(for: model.rating) {
                Text(guide)
                    .font(.footnote).foregroundStyle(DesignTokens.onSurface)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("review.guide")
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(Panel())
    }

    /// `😋 4점 · 또 가고 싶어요`
    private var caption: String {
        let text = ReviewModel.caption(for: model.rating)
        guard let face = ReviewModel.emoji(for: model.rating) else { return text }
        return "\(face) \(text)"
    }

    private var tagsCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text(ReviewModel.tagsTitle).font(.rounded(.subheadline)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("review.tagsTitle")
            FlowLayout {
                ForEach(ReviewTag.allCases, id: \.self) { tag in tagButton(tag) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Panel())
    }

    private func tagButton(_ tag: ReviewTag) -> some View {
        let selected = model.tags.contains(tag)
        return Button { model.toggle(tag) } label: {
            SelectablePill(emoji: tag.emoji, title: tag.label, selected: selected)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("review.tag.\(tag.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Button {
                withAnimation(.easeOut(duration: DesignTokens.Motion.fast)) { showsContent.toggle() }
            } label: {
                HStack {
                    Text("상세 리뷰 더 쓰기 (선택)").font(.rounded(.subheadline))
                    Spacer()
                    Image(systemName: showsContent ? "chevron.up" : "chevron.down")
                }
                .foregroundStyle(DesignTokens.onSurface)
                .frame(minHeight: DesignTokens.Size.selectablePill)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.toggleContent")
            if showsContent {
                ZStack(alignment: .topLeading) {
                    if model.content.isEmpty {
                        Text("원하시면 음식이나 분위기에 대한 한줄평을 남겨주세요.")
                            .font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
                            .padding(.horizontal, DesignTokens.Size.editorInset).padding(.vertical, DesignTokens.Space.sm)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $model.content)
                        .font(.body).foregroundStyle(DesignTokens.onSurface)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: DesignTokens.Size.editorMin)
                        .accessibilityIdentifier("review.content")
                }
                .padding(DesignTokens.Space.sm)
                .background(DesignTokens.surfaceLow, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                    .stroke(model.isOverLimit ? DesignTokens.error : Color.clear))
                Text(model.countText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(model.isOverLimit ? DesignTokens.error : DesignTokens.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityIdentifier("review.count")
            }
        }
        .modifier(Panel())
    }

    private var submitButton: some View {
        Button {
            Task {
                if let outcome = await model.submit() { onOutcome(outcome) }
            }
        } label: {
            Text("평점 등록하기")
        }
        .buttonStyle(.primaryAction(enabled: model.canSubmit))
        .disabled(!model.canSubmit)
        .accessibilityIdentifier("review.submit")
    }
}

private struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(DesignTokens.Space.md)
            .whiteCard(radius: DesignTokens.Radius.panel)
    }
}
