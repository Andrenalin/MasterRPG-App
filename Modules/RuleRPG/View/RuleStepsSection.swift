// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import SwiftUI

/// The typed steps of a Rule in its view: each with its kind and what it does, and their editor.
struct RuleStepsSection: View {
    let root: RuleRootModel
    let model: RuleModel

    @State private var editing: RuleStepEditing?

    /// Rules on creating a character or raising a level, and any that has steps.
    static func isShown(for model: RuleModel) -> Bool {
        model.entries.contains { $0.step != nil } || model.tags.contains { tag in
            tag == "character-creation" || tag == "level-up"
        }
    }

    var body: some View {
        if let characterRoot = root.characterRoot, Self.isShown(for: model) {
            Section {
                ForEach(model.entries.filter { $0.step != nil }) { entry in
                    Button {
                        editing = RuleStepEditing(stepId: entry.id)
                    } label: {
                        RuleStepSummaryRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    editing = RuleStepEditing(stepId: nil)
                } label: {
                    Label {
                        Text("Edit Steps…", bundle: .ruleModule)
                    } icon: {
                        Image(systemName: "list.bullet.clipboard")
                    }
                }
            } header: {
                Text("Steps", bundle: .ruleModule)
                    .font(.headline)
            }
            .sizedSheet(
                isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), idealSize: .panelSheet
            ) {
                if let editing {
                    CharacterRuleStepsEditorSheet(characterRoot: characterRoot, ruleId: model.id, stepId: editing.stepId)
                }
            }
        }
    }
}

private struct RuleStepEditing: Equatable {
    var stepId: UUID?
}

private struct RuleStepSummaryRow: View {
    let entry: RuleEntryModel

    var body: some View {
        if let step = entry.step {
            Label {
                VStack(alignment: .leading) {
                    Text(verbatim: entry.name)
                    Text(verbatim: step.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: step.kind.systemImage)
                    .accessibilityLabel(Text(step.kind.displayName))
            }
            .contentShape(.rect)
        }
    }
}

#Preview(traits: .mockData) {
    RuleStepsSection(root: .preview, model: .preview)
}

#endif
