import SwiftUI
import TastileCore

/// 하트로 저장한 뒤 올라오는 `폴더에 넣기` 창. 닫아도 저장은 남는다.
struct FolderPickerSheet: View {
    let model: FolderModel

    @State private var creating = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Space.sm) {
                    Button { creating = true } label: {
                        Text("+ 새 리스트")
                    }
                    .buttonStyle(.secondaryAction)
                    .accessibilityIdentifier("folderPicker.new")
                    if let message = model.message { ErrorText(message: message) }
                    if model.checkFailed { ErrorText(message: FolderModel.checkFailureMessage) }
                    if model.loadFailed { ErrorText(message: "리스트를 불러오지 못했어요") }
                    ForEach(model.folders) { folder in row(folder) }
                }
                .padding(DesignTokens.Space.md)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("folderPicker.sheet")
            .background(DesignTokens.background.ignoresSafeArea())
            .navigationTitle("리스트에 넣기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { model.closePicker() }.accessibilityIdentifier("folderPicker.close")
                }
            }
            .navigationDestination(isPresented: $creating) {
                FolderForm(model: model, folder: nil) { creating = false }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await model.loadPicker() }
    }

    private func row(_ folder: BookmarkFolder) -> some View {
        let checked = model.checked.contains(folder.id)
        return Button { Task { await model.toggle(folderId: folder.id) } } label: {
            HStack(spacing: DesignTokens.Space.md) {
                EmojiBadge(emoji: folder.emoji)
                Text(folder.name).font(.rounded(.body)).foregroundStyle(DesignTokens.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(checked ? DesignTokens.warmOrange : DesignTokens.outlineVariant)
            }
            .padding(DesignTokens.Space.md)
            .whiteCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("folderPicker.folder.\(folder.id)")
    }
}
