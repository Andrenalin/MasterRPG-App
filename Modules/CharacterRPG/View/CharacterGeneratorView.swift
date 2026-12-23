// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// "New Character from Rule": the Rule, its choices with re-roll and lock, and the values of the Character they give.
/// Nothing is saved before "Create".
struct CharacterGeneratorView: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        ManagedNavigationStack(name: "CharacterGenerator") {
            Form {
                CharacterGeneratorRuleSection(model: model)
                if model.hasActions, let run = model.run {
                    if !model.levelUpRules.isEmpty {
                        CharacterGeneratorLevelSection(model: model)
                    }
                    if !model.availableModels.isEmpty {
                        CharacterGeneratorConceptSection(model: model)
                    }
                    Section {
                        TextField(text: $model.name, prompt: Text(model.suggestedName)) {
                            Text("Name", bundle: .module)
                        }
                    } header: {
                        Text("Name", bundle: .module)
                    }
                    Section {
                        ForEach(run.activeSlots) { slot in
                            CharacterGeneratorSlotRow(model: model, run: run, slot: slot)
                        }
                    } header: {
                        Text("Choices", bundle: .module)
                    }
                    CharacterGeneratorValuesSection(model: model)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("New Character from Rule", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.close()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                    .disabled(model.isCreating)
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
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            model.create()
                        } label: {
                            Text("Create", bundle: .module)
                        }
                        .disabled(model.isCreating || model.isReading)
                    }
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
        .interactiveDismissDisabled(model.isCreating)
        // The edited lines are run again when the editor closes.
        .sheet(item: Binding { model.stepEditor.map(CharacterRuleStepEditorSheet.init) } set: { if $0 == nil { model.stepEditor = nil } },
               onDismiss: model.load) { sheet in
            CharacterRuleStepEditorView(model: sheet.model)
        }
    }
}

/// The Rule that is followed, and reading it into its actions.
private struct CharacterGeneratorRuleSection: View {
    @Bindable var model: CharacterGeneratorModel

    private var selection: Binding<UUID?> {
        Binding { model.ruleId } set: { model.choose($0) }
    }

    var body: some View {
        Section {
            if model.rules.isEmpty {
                Text("There is no Rule on creating a character. \"New Rule from PDF\" makes one from a rulebook.", bundle: .module)
            } else {
                Picker(selection: selection) {
                    ForEach(model.rules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Rule", bundle: .module)
                }
                if let ruleId = model.ruleId {
                    Button {
                        model.editSteps(of: ruleId)
                    } label: {
                        Label {
                            Text("Edit Steps…", bundle: .module)
                        } icon: {
                            Image(systemName: "list.bullet.clipboard")
                        }
                    }
                }
                if model.availableModels.isEmpty {
                    if !model.hasActions {
                        Text("No language model is available to read the Rule. You can write its action lines in the Rule.", bundle: .module)
                    }
                } else {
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
                            if model.hasActions {
                                Text("Read the Rule Again", bundle: .module)
                            } else {
                                Text("Read the Rule", bundle: .module)
                            }
                        }
                    }
                }
            }
        } footer: {
            if model.hasActions {
                Text("The Rule has action lines (⚙). Change them in the Rule; reading it again replaces them.", bundle: .module)
            } else if !model.rules.isEmpty {
                Text("The model reads the Rule once and writes its steps as action lines into it. Check them; after that a character is made without a model.", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleStepEditorSheet: Identifiable {
    let model: CharacterRuleStepEditorModel

    var id: ObjectIdentifier { ObjectIdentifier(model) }
}

private struct CharacterGeneratorLevelSection: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        Section {
            Stepper(value: Binding { model.level } set: { model.setLevel($0) }, in: 1...CharacterRuleAction.largestLevel) {
                Text("Level \(model.level)", bundle: .module)
            }
            if model.level > 1 {
                Picker(selection: Binding { model.levelUpRuleId } set: { model.chooseLevelUp($0) }) {
                    ForEach(model.levelUpRules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Level-Up Rule", bundle: .module)
                }
                if let ruleId = model.levelUpRuleId {
                    Button {
                        model.editSteps(of: ruleId)
                    } label: {
                        Label {
                            Text("Edit Level-Up Steps…", bundle: .module)
                        } icon: {
                            Image(systemName: "list.bullet.clipboard")
                        }
                    }
                }
            }
        } header: {
            Text("Level", bundle: .module)
        }
    }
}

/// What kind of Character the model is to make.
private struct CharacterGeneratorConceptSection: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        Section {
            TextField(text: $model.concept, axis: .vertical) {
                Text("A grumpy dwarf who guards a bridge", bundle: .module)
            }
            if model.isAdvising {
                LabeledContent {
                    ProgressView()
                } label: {
                    Text("Fitting the Character", bundle: .module)
                }
            } else {
                Button {
                    model.fitToConcept()
                } label: {
                    Label {
                        Text("Fit to Concept", bundle: .module)
                    } icon: {
                        Image(systemName: "wand.and.stars")
                    }
                }
            }
            if let description = model.advice?.description, !description.isEmpty {
                Text(verbatim: description)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Concept", bundle: .module)
        } footer: {
            Text("The model chooses among what the Rules offer and spreads the points to fit. Locked choices stay. Private Cloud Compute also writes a name, a story and tags.", bundle: .module)
        }
    }
}

/// One choice: what it is about, what it gave, re-roll, lock, and the options to change it.
private struct CharacterGeneratorSlotRow: View {
    let model: CharacterGeneratorModel
    let run: CharacterRuleRun
    let slot: CharacterRuleRun.Slot

    var body: some View {
        let isLocked = run.locked.contains(slot.id)
        let name = run.actions[slot.id].slotName
        VStack(alignment: .leading) {
            HStack {
                CharacterGeneratorSlotTitle(action: run.actions[slot.id])
                Spacer()
                Button {
                    model.toggleLock(slot.id)
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : "lock.open")
                }
                .accessibilityLabel(isLocked ? Text("Unlock \(name)", bundle: .module) : Text("Lock \(name)", bundle: .module))
                Button {
                    model.roll(slot.id)
                } label: {
                    Image(systemName: "dice")
                }
                .accessibilityLabel(Text("Roll \(name) Again", bundle: .module))
            }
            // Without a style of their own the whole row would press both buttons.
            .buttonStyle(.borderless)
            CharacterGeneratorSlotValue(model: model, run: run, slot: slot)
        }
    }
}

private struct CharacterGeneratorSlotTitle: View {
    let action: CharacterRuleAction

    var body: some View {
        switch action.kind {
        case let .pick(name, _), let .choose(name, _, _):
            Text(verbatim: name).font(.headline)
        case let .spread(total, _, minimum, maximum):
            Text("\(total) points, \(minimum) to \(maximum) each", bundle: .module).font(.headline)
        case let .add(amount, _):
            Text("Bonus \(amount, format: .number.sign(strategy: .always()))", bundle: .module).font(.headline)
        case let .pool(total, _):
            Text("\(total) points", bundle: .module).font(.headline)
        case .take, .set, .formula, .blueprint:
            EmptyView()
        }
    }
}

/// What a choice gave, as the control that changes it.
private struct CharacterGeneratorSlotValue: View {
    let model: CharacterGeneratorModel
    let run: CharacterRuleRun
    let slot: CharacterRuleRun.Slot

    var body: some View {
        switch run.results[slot.id] {
        case let .choice(chosen):
            if run.count(of: slot) > 1 {
                Text(verbatim: chosen.joined(separator: ", "))
            } else {
                CharacterGeneratorOptionPicker(options: run.options(of: slot), chosen: chosen.first ?? "") {
                    model.change(slot.id, to: .choice([$0]))
                }
            }
        case let .add(name):
            CharacterGeneratorOptionPicker(options: run.options(of: slot), chosen: name) {
                model.change(slot.id, to: .add($0))
            }
        case let .spread(values):
            CharacterGeneratorSpreadView(limits: run.pointLimits(of: slot), values: values) {
                model.change(slot.id, to: .spread($0))
            }
        case nil:
            Text("Nothing to choose from", bundle: .module)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CharacterGeneratorOptionPicker: View {
    let options: [String]
    let chosen: String
    let onChoose: (String) -> Void

    var body: some View {
        Picker(selection: Binding { chosen } set: { onChoose($0) }) {
            ForEach(options, id: \.self) { option in
                Text(verbatim: option).tag(option)
            }
        } label: {
            Text("Option", bundle: .module)
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

/// The points of a spread, one stepper for each name. A change may leave the total; the line under it says so.
private struct CharacterGeneratorSpreadView: View {
    let limits: (total: Int, names: [(name: String, start: Int, maximum: Int)])
    let values: [String: Int]
    let onChange: ([String: Int]) -> Void

    var body: some View {
        ForEach(limits.names, id: \.name) { entry in
            Stepper(value: value(of: entry.name), in: entry.start...max(entry.start, entry.maximum)) {
                LabeledContent {
                    Text(values[entry.name, default: entry.start], format: .number)
                        .monospacedDigit()
                } label: {
                    Text(verbatim: entry.name)
                }
            }
        }
        let spent = values.values.reduce(0, +)
        if spent != limits.total {
            Text("\(spent) of \(limits.total) points are used.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }

    private func value(of name: String) -> Binding<Int> {
        Binding {
            values[name, default: 0]
        } set: { newValue in
            var changed = values
            changed[name] = newValue
            onChange(changed)
        }
    }
}

/// The entries of the Character as it will be saved.
private struct CharacterGeneratorValuesSection: View {
    let model: CharacterGeneratorModel

    var body: some View {
        let values = model.values
        Section {
            ForEach(model.sheet.fields) { field in
                LabeledContent {
                    Text(verbatim: values[field.id] ?? "")
                        .monospacedDigit()
                } label: {
                    Text(verbatim: field.name)
                }
                .foregroundStyle(field.expression == nil ? .primary : .secondary)
            }
        } header: {
            Text("Character", bundle: .module)
        }
    }
}

#endif
