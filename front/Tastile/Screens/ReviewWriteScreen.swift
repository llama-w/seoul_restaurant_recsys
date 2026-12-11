import SwiftUI
import TastileCore

/// 리뷰 쓰기: 음식 별점(1~5, 3점에서 시작) + 선택 버튼(0~5개, place-review-tags.md) + 선택 본문.
/// 별점마다 추천에 생기는 일을 보여 주고, 5점은 등록 전에 한 번 묻는다 (front-map-dots.md "별점 기본 3점").
struct ReviewWriteScreen: View {
    @State private var model: ReviewModel
    @State private var showsContent = false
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
                Text(model.place.name).font(.headline).foregroundStyle(DesignTokens.onSurface)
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
            Text(ReviewModel.ratingTitle).font(.headline).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("review.title")
            Text(ReviewModel.caption(for: model.rating))
                .font(.subheadline).foregroundStyle(model.rating == nil ? DesignTokens.onSurfaceVariant : DesignTokens.primary)
                .accessibilityIdentifier("review.caption")
            Text(ReviewModel.ratingHint)
                .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                .accessibilityIdentifier("review.hint")
            HStack(spacing: DesignTokens.Space.sm) {
                ForEach(1...5, id: \.self) { value in
                    let on = value <= (model.rating ?? 0)
                    Button { model.rating = value } label: {
                        Image(systemName: on ? "star.fill" : "star")
                            .font(.title)
                            .foregroundStyle(on ? DesignTokens.starAmber : DesignTokens.outlineVariant)
                            .frame(width: 44, height: 44)
                    }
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

    private var tagsCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Text(ReviewModel.tagsTitle).font(.subheadline.weight(.semibold)).foregroundStyle(DesignTokens.onSurface)
                .accessibilityIdentifier("review.tagsTitle")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: DesignTokens.Space.sm)],
                      alignment: .leading, spacing: DesignTokens.Space.sm) {
                ForEach(ReviewTag.allCases, id: \.self) { tag in tagButton(tag) }
            }
        }
        .modifier(Panel())
    }

    private func tagButton(_ tag: ReviewTag) -> some View {
        let selected = model.tags.contains(tag)
        return Button { model.toggle(tag) } label: {
            Text(tag.label).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Color.white : DesignTokens.onSurface)
                .background(selected ? DesignTokens.warmOrange : DesignTokens.surfaceLowest,
                            in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                    .stroke(selected ? DesignTokens.warmOrange : DesignTokens.outlineVariant))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review.tag.\(tag.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            Button {
                withAnimation(.easeOut(duration: DesignTokens.Motion.fast)) { showsContent.toggle() }
            } label: {
                HStack {
                    Text("상세 리뷰 더 쓰기 (선택)").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: showsContent ? "chevron.up" : "chevron.down")
                }
                .foregroundStyle(DesignTokens.onSurface)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.toggleContent")
            if showsContent {
                ZStack(alignment: .topLeading) {
                    if model.content.isEmpty {
                        Text("원하시면 음식이나 분위기에 대한 한줄평을 남겨주세요.")
                            .font(.body).foregroundStyle(DesignTokens.onSurfaceVariant)
                            .padding(.horizontal, 5).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $model.content)
                        .font(.body).foregroundStyle(DesignTokens.onSurface)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 120)
                        .accessibilityIdentifier("review.content")
                }
                .padding(DesignTokens.Space.sm)
                .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.card)
                    .stroke(model.isOverLimit ? DesignTokens.error : DesignTokens.outlineVariant))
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
            Text("평점 등록하기").font(.body.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(model.canSubmit ? DesignTokens.primary : DesignTokens.outlineVariant,
                            in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
        }
        .disabled(!model.canSubmit)
        .accessibilityIdentifier("review.submit")
    }
}

private struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(DesignTokens.Space.md)
            .background(DesignTokens.surfaceLowest, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.panel))
            .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.panel).stroke(DesignTokens.outlineVariant))
    }
}
