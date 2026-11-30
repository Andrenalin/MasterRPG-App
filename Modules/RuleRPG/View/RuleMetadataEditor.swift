// @copyright André Trettin

import SwiftUI

/// The source labels being typed, saved once instead of on every keystroke: each keystroke ran a
/// forced save of the whole Rule (an undo step and a CloudKit export each, with large Foundry
/// payloads). See CODE_AUDIT_31 §7.3.
@MainActor @Observable
final class RuleMetadataDraftModel {
    private(set) var itemId: UUID?
    var metadata = RuleSourceMetadata.empty
    @ObservationIgnored private var stored = RuleSourceMetadata.empty

    var hasChanges: Bool { metadata != stored }

    /// Takes the stored labels for another Rule, or an external change while nothing is typed.
    func reset(itemId: UUID, metadata: RuleSourceMetadata) {
        guard itemId != self.itemId || !hasChanges else { return }
        self.itemId = itemId
        self.metadata = metadata
        stored = metadata
    }

    /// Hands the typed labels to `save` once, when they differ from the stored ones.
    func commit(_ save: (UUID, RuleSourceMetadata) -> Void) {
        guard let itemId, hasChanges else { return }
        save(itemId, metadata)
        stored = metadata
    }
}

struct RuleMetadataEditor: View {
    let root: RuleRootModel
    let model: RuleModel

    @State private var draft = RuleMetadataDraftModel()
    @FocusState private var isEditing: Bool

    var body: some View {
        Section {
            TextField(
                String(localized: "Source Identifier", bundle: .ruleModule),
                text: binding(\.sourceIdentifier)
            )
            TextField(
                String(localized: "System", bundle: .ruleModule),
                text: binding(\.systemTitle)
            )
            TextField(
                String(localized: "System ID", bundle: .ruleModule),
                text: binding(\.systemId)
            )
            TextField(
                String(localized: "Version", bundle: .ruleModule),
                text: binding(\.systemVersion)
            )
            TextField(
                String(localized: "Package", bundle: .ruleModule),
                text: binding(\.packageName)
            )
            TextField(
                String(localized: "Package Identifier", bundle: .ruleModule),
                text: binding(\.packageIdentifier)
            )
            TextField(
                String(localized: "Document ID", bundle: .ruleModule),
                text: binding(\.documentId)
            )
            TextField(
                String(localized: "Document Type", bundle: .ruleModule),
                text: binding(\.documentType)
            )
            TextField(
                String(localized: "Subtype", bundle: .ruleModule),
                text: binding(\.subtype)
            )
            TextField(
                String(localized: "Rule Category", bundle: .ruleModule),
                text: binding(\.ruleCategory)
            )
            TextField(
                String(localized: "Image Path", bundle: .ruleModule),
                text: binding(\.imagePath)
            )
            if model.sourcePayload != nil {
                LabeledContent(
                    String(localized: "Normalized Source", bundle: .ruleModule)
                ) {
                    Label(
                        String(localized: "Retained", bundle: .ruleModule),
                        systemImage: "checkmark.shield"
                    )
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Rule Source", bundle: .ruleModule)
        } footer: {
            if model.sourcePayload != nil {
                Text(
                    "Editing source labels does not alter the retained normalized Foundry payload.",
                    bundle: .ruleModule
                )
            }
        }
        .focused($isEditing)
        .onSubmit(commit)
        .onChange(of: isEditing) { _, editing in
            if !editing { commit() }
        }
        .onChange(of: model.id, initial: true) { oldId, _ in
            if oldId != model.id { commit() }
            draft.reset(itemId: model.id, metadata: model.sourceMetadata)
        }
        .onChange(of: model.sourceMetadata) { _, metadata in
            draft.reset(itemId: model.id, metadata: metadata)
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let editController = root.editController
        draft.commit { itemId, metadata in
            editController.reset(sourceMetadata: metadata, itemId: itemId, forceSave: true)
        }
    }

    private func binding(
        _ keyPath: WritableKeyPath<RuleSourceMetadata, String>
    ) -> Binding<String> {
        Binding {
            draft.metadata[keyPath: keyPath]
        } set: { value in
            draft.metadata[keyPath: keyPath] = value
        }
    }
}

#Preview(traits: .mockData) {
    RuleMetadataEditor(root: .preview, model: .preview)
}
