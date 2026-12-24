// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// "Level Up" of a Character: the level-up Rule, its choices with re-roll and lock, and the values that change. Nothing is
/// saved before "Apply".
struct CharacterLevelUpView: View {
    @Bindable var model: CharacterLevelUpModel

    var body: some View {
        ManagedNavigationStack(name: "CharacterLevelUp") {
            Form {
                CharacterLevelUpRuleSection(model: model)
                if model.hasActions, let run = model.run {
                    if !run.activeSlots.isEmpty {
                        Section {
                            ForEach(run.activeSlots) { slot in
                                CharacterGeneratorSlotRow(model: model, run: run, slot: slot)
                            }
                        } header: {
                            Text("Choices", bundle: .module)
                        }
                    }
                    CharacterLevelUpChangesSection(changes: model.changes)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Level Up \(model.character?.name ?? "")", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.close()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                if model.hasActions {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            model.rollAll()
                        } label: {
                            Label {
                                Text("Roll All", bundle: .module)
                            } icon: {
                                Image(systemName: "dice")
                            }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.apply()
                    } label: {
                        Text("Apply", bundle: .module)
                    }
                    .disabled(!model.canApply)
                }
            }
            .alert(
                Text("That did not work", bundle: .module),
                isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
                presenting: model.failure
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { message in
                Text(message)
            }
        }
        // The edited lines are run again when the editor closes.
        .sheet(item: Binding { model.stepEditor.map(CharacterLevelUpStepEditorSheet.init) } set: { if $0 == nil { model.stepEditor = nil } },
               onDismiss: model.load) { sheet in
            CharacterRuleStepEditorView(model: sheet.model)
        }
    }
}

private struct CharacterLevelUpStepEditorSheet: Identifiable {
    let model: CharacterRuleStepEditorModel

    var id: ObjectIdentifier { ObjectIdentifier(model) }
}

/// The level-up Rule and the level the Character has.
private struct CharacterLevelUpRuleSection: View {
    let model: CharacterLevelUpModel

    var body: some View {
        Section {
            if model.rules.isEmpty {
                Text("There is no Rule on raising a level. \"New Rule from PDF\" makes one from a rulebook, or give a Rule the tag level-up.", bundle: .module)
            } else {
                Picker(selection: Binding { model.ruleId } set: { model.choose($0) }) {
                    ForEach(model.rules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Level-Up Rule", bundle: .module)
                }
                Stepper(value: Binding { model.level } set: { model.setLevel($0) }, in: ValueModel.levelRange) {
                    Text("Level \(model.level) → \(model.newLevel)", bundle: .module)
                }
                Button {
                    model.editSteps()
                } label: {
                    Label {
                        Text("Edit Steps…", bundle: .module)
                    } icon: {
                        Image(systemName: "list.bullet.clipboard")
                    }
                }
                if !model.hasActions, !model.availableModels.isEmpty {
                    CharacterLevelUpReadRows(model: model)
                }
            }
        } footer: {
            if !model.rules.isEmpty, !model.hasActions {
                Text("This Rule has no steps that run. Set them up with \"Edit Steps…\" or let a model read the Rule.", bundle: .module)
            }
        }
    }
}

/// Reading the level-up Rule into its steps with a model.
private struct CharacterLevelUpReadRows: View {
    @Bindable var model: CharacterLevelUpModel

    var body: some View {
        Picker(selection: $model.writerModel) {
            ForEach(model.availableModels) { writer in
                Text(writer.title).tag(writer)
            }
        } label: {
            Text("Model", bundle: .module)
        }
        if model.isReading {
            LabeledContent {
                ProgressView()
            } label: {
                Text("Reading the Rule", bundle: .module)
            }
        } else {
            Button {
                model.readRule()
            } label: {
                Text("Read the Rule", bundle: .module)
            }
        }
    }
}

private struct CharacterLevelUpChangesSection: View {
    let changes: [CharacterLevelUpChange]

    var body: some View {
        Section {
            if changes.isEmpty {
                Text("Only the level changes.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            ForEach(changes) { change in
                LabeledContent {
                    if change.old.isEmpty {
                        Text(verbatim: change.new)
                    } else {
                        Text(verbatim: "\(change.old) → \(change.new)")
                    }
                } label: {
                    Text(verbatim: change.name)
                }
                .monospacedDigit()
            }
        } header: {
            Text("Changes", bundle: .module)
        }
    }
}

#endif
