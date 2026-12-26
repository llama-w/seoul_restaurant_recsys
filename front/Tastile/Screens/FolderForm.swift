import SwiftUI
import TastileCore

/// 폴더 만들기·고치기: 이름, 그림, 공개 토글(기본 비공개). `folder`가 nil이면 만든다.
struct FolderForm: View {
    let model: FolderModel
    let folder: BookmarkFolder?
    let onDone: () -> Void

    @State private var name: String
    @State private var emoji: String
    @State private var isPublic: Bool
    @State private var saving = false
    @State private var saved = false

    init(model: FolderModel, folder: BookmarkFolder?, onDone: @escaping () -> Void) {
        self.model = model
        self.folder = folder
        self.onDone = onDone
        _name = State(initialValue: folder?.name ?? "")
        _emoji = State(initialValue: folder?.emoji ?? FolderModel.defaultEmoji)
        _isPublic = State(initialValue: folder?.visibility == .public)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                TextField("리스트 이름 (\(FolderModel.maxNameLength)자까지)", text: $name)
                    .font(.rounded(.body))
                    .padding(DesignTokens.Space.md)
                    .whiteCard()
                    .accessibilityIdentifier("folder.name")
                emojiPicker
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    Toggle("공개", isOn: $isPublic)
                        .font(.rounded(.body)).tint(DesignTokens.warmOrange)
                        .accessibilityIdentifier("folder.visibility")
                    Text(isPublic ? "다른 사람이 닉네임과 함께 볼 수 있어요" : "나만 봐요")
                        .font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                }
                .padding(DesignTokens.Space.md)
                .whiteCard()
                if let message = model.message { ErrorText(message: message) }
                Button(folder == nil ? "만들기" : "저장", action: save)
                    .buttonStyle(.primaryAction(enabled: canSave))
                    .disabled(!canSave)
                    .accessibilityIdentifier("folder.save")
            }
            .padding(DesignTokens.Space.md)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle(folder == nil ? "새 리스트" : "리스트 고치기")
        .navigationBarTitleDisplayMode(.inline)
        // 저장 없이 나가면 폼의 오류를 지운다. 저장한 뒤의 문구(가게 넣기 실패)는 고르기 창이 보인다
        .onDisappear { if !saved { model.dismissMessage() } }
    }

    private var canSave: Bool { FolderModel.canSave(name: name) && !saving }

    private var emojiPicker: some View {
        // 서버에서 온 그림이 목록에 없어도 고른 채로 보인다
        let emojis = FolderModel.emojis.contains(emoji) ? FolderModel.emojis : [emoji] + FolderModel.emojis
        return FlowLayout {
            ForEach(emojis, id: \.self) { item in
                Button { emoji = item } label: {
                    Text(item).font(.title2)
                        .padding(DesignTokens.Space.sm)
                        .background(item == emoji ? DesignTokens.primaryContainerSoft : DesignTokens.surfaceLowest, in: Circle())
                        .overlay(Circle().stroke(item == emoji ? DesignTokens.warmOrange : Color.clear,
                                                 lineWidth: DesignTokens.Size.selectedBorder))
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(item == emoji ? .isSelected : [])
            }
        }
    }

    private func save() {
        saving = true
        Task {
            let visibility: FolderVisibility = isPublic ? .public : .private
            let ok: Bool
            if let folder {
                ok = await model.update(id: folder.id, name: name, emoji: emoji, visibility: visibility)
            } else {
                ok = await model.create(name: name, emoji: emoji, visibility: visibility)
            }
            saving = false
            saved = ok
            if ok { onDone() }
        }
    }
}
