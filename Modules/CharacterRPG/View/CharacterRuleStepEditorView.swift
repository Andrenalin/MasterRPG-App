// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The steps of a creation or level-up Rule with their action lines: lines are added with pickers and removed by swiping
/// or with their button.
struct CharacterRuleStepEditorView: View {
    @Bindable var model: CharacterRuleStepEditorModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ManagedNavigationStack(name: "CharacterRuleStepEditor") {
            Form {
                ForEach(model.steps) { step in
                    CharacterRuleStepSection(model: model, step: step)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text(verbatim: model.ruleName))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done", bundle: .module)
                    }
                }
            }
            .sheet(isPresented: Binding { model.addingStepId != nil } set: { if !$0 { model.addingStepId = nil } }) {
                CharacterRuleLineFormView(model: model)
            }
        }
    }
}

private struct CharacterRuleStepSection: View {
    let model: CharacterRuleStepEditorModel
    let step: CharacterRuleStepEditorModel.Step

    var body: some View {
        Section {
            ForEach(Array(step.lines.enumerated()), id: \.offset) { offset, line in
                HStack {
                    Text(verbatim: LinkBuilder.labels(in: line))
                    Spacer()
                    Button(role: .destructive) {
                        model.remove(at: IndexSet(integer: offset), from: step.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Remove Line", bundle: .module))
                }
            }
            .onDelete { model.remove(at: $0, from: step.id) }
            Button {
                model.startAdding(to: step.id)
            } label: {
                Label {
                    Text("Add Line", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text(verbatim: step.title)
        } footer: {
            if !step.words.isEmpty {
                Text(verbatim: LinkBuilder.labels(in: step.words))
                    .lineLimit(4)
            }
        }
    }
}

/// The pickers of one new line, with the line as it will be written.
private struct CharacterRuleLineFormView: View {
    @Bindable var model: CharacterRuleStepEditorModel

    var body: some View {
        ManagedNavigationStack(name: "CharacterRuleLine") {
            Form {
                Section {
                    Picker(selection: $model.draft.kind) {
                        ForEach(CharacterRuleLineDraft.Kind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    } label: {
                        Text("Action", bundle: .module)
                    }
                }
                CharacterRuleLineFields(model: model)
                Section {
                    TextField(text: $model.draft.conditionName) {
                        Text("Only if this value…", bundle: .module)
                    }
                    TextField(text: $model.draft.conditionValue) {
                        Text("…is this", bundle: .module)
                    }
                } header: {
                    Text("Condition", bundle: .module)
                }
                if let line = model.draftLine {
                    Section {
                        Text(verbatim: LinkBuilder.labels(in: line))
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Add Line", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.addingStepId = nil
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.addDraft()
                    } label: {
                        Text("Add", bundle: .module)
                    }
                    .disabled(model.draftLine == nil)
                }
            }
        }
    }
}

private struct CharacterRuleLineFields: View {
    @Bindable var model: CharacterRuleStepEditorModel

    var body: some View {
        let kind = model.draft.kind
        Section {
            if kind != .pool, kind != .spread, kind != .add {
                TextField(text: $model.draft.name) {
                    Text("Name of the value", bundle: .module)
                }
            }
            if kind.usesTable {
                if model.tables.isEmpty {
                    Text("There is no Table in the library.", bundle: .module)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(selection: $model.draft.tableId) {
                        ForEach(model.tables) { table in
                            Text(verbatim: table.name).tag(Optional(table.id))
                        }
                    } label: {
                        Text("Table", bundle: .module)
                    }
                }
            }
            if kind == .choose || kind == .spread || kind == .add {
                TextField(text: $model.draft.list, axis: .vertical) {
                    if kind == .choose {
                        Text("Options, separated by commas", bundle: .module)
                    } else {
                        Text("Values, separated by commas", bundle: .module)
                    }
                }
            }
            if kind == .choose || kind == .spread || kind == .pool || kind == .add {
                Stepper(value: $model.draft.amount, in: -CharacterRuleAction.largestNumber...CharacterRuleAction.largestNumber) {
                    if kind == .choose {
                        Text("How many: \(model.draft.amount)", bundle: .module)
                    } else if kind == .add {
                        Text("Amount: \(model.draft.amount)", bundle: .module)
                    } else {
                        Text("Points: \(model.draft.amount)", bundle: .module)
                    }
                }
            }
            if kind == .spread {
                Stepper(value: $model.draft.minimum, in: 0...CharacterRuleAction.largestNumber) {
                    Text("At least: \(model.draft.minimum)", bundle: .module)
                }
                Stepper(value: $model.draft.maximum, in: 0...CharacterRuleAction.largestNumber) {
                    Text("At most: \(model.draft.maximum)", bundle: .module)
                }
            }
            if kind == .set || kind == .formula {
                TextField(text: $model.draft.value) {
                    if kind == .formula {
                        Text("Expression, for example Body + Armor", bundle: .module)
                    } else {
                        Text("Value", bundle: .module)
                    }
                }
            }
        } footer: {
            if kind == .pool {
                Text("Each row of the Table is one value. Its text gives the limits, for example 4-8.", bundle: .module)
            }
        }
    }
}

extension CharacterRuleLineDraft.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .pick: LocalizedStringResource("Pick from a Table", bundle: .module)
        case .take: LocalizedStringResource("Take a whole Table", bundle: .module)
        case .pool: LocalizedStringResource("Point Pool from a Table", bundle: .module)
        case .choose: LocalizedStringResource("Choose from a List", bundle: .module)
        case .spread: LocalizedStringResource("Spread Points", bundle: .module)
        case .add: LocalizedStringResource("Bonus", bundle: .module)
        case .set: LocalizedStringResource("Set a Value", bundle: .module)
        case .formula: LocalizedStringResource("Formula", bundle: .module)
        }
    }
}

#endif
