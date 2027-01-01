// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The editor of one step: its words, its kind and the fields that kind has. What changed is written when the editor is
/// left.
struct CharacterRuleStepDetailView: View {
    let model: CharacterRuleStepEditorModel
    let stepId: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var draft: CharacterCreationRule.Step?
    @State private var openedId: UUID?

    var body: some View {
        Form {
            if let draft = Binding($draft) {
                Section {
                    TextField(text: draft.title) {
                        Text("Title", bundle: .module)
                    }
                    TextField(text: draft.text, axis: .vertical) {
                        Text("Words of the step", bundle: .module)
                    }
                } header: {
                    Text("Step", bundle: .module)
                }
                CharacterRuleStepBodyFields(model: model, stepId: stepId, draft: draft, commit: commit)
                if draft.wrappedValue.step?.kind != .listEntry, draft.wrappedValue.step?.kind != .write {
                    CharacterRuleStepSubStepsSection(model: model, stepId: stepId, givesEntries: draft.wrappedValue.step?.kind.givesEntries == true) {
                        commit()
                        openedId = model.add(to: stepId)
                    }
                }
                Section {
                    Button(role: .destructive) {
                        // The draft stays: the fields' bindings force-unwrap it until the editor is gone, and writing it
                        // back for a removed step does nothing.
                        model.remove(stepId)
                        dismiss()
                    } label: {
                        Text("Delete Step", bundle: .module)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text(verbatim: draft?.title ?? ""))
        .navigationBarTitleDisplayModeAll(.inline)
        .navigationDestination(item: $openedId) { id in
            CharacterRuleStepDetailView(model: model, stepId: id)
        }
        .onAppear {
            draft = model.step(stepId)
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        guard let draft else { return }
        model.update(draft)
    }
}

/// The type of a step and the fields that type has: sections of the step's form, and of its card in a Rule view.
struct CharacterRuleStepBodyFields: View {
    let model: CharacterRuleStepEditorModel
    let stepId: UUID
    @Binding var draft: CharacterCreationRule.Step
    /// Writes the draft, before something is changed that reads the written step.
    let commit: () -> Void

    var body: some View {
        Section {
            LabeledContent {
                Picker(selection: kind) {
                    Text("Text only", bundle: .module).tag(RuleStep.Kind?.none)
                    ForEach(RuleStep.Kind.allCases) { kind in
                        Label {
                            Text(kind.displayName)
                        } icon: {
                            Image(systemName: kind.systemImage)
                        }
                        .tag(Optional(kind))
                    }
                } label: {
                    Text("Step Type", bundle: .module)
                }
                .labelsHidden()
            } label: {
                Text("Step Type", bundle: .module)
            }
        }
        if let current = draft.step {
            let step = step(or: current)
            CharacterRuleStepFields(step: step, tables: model.tables, lists: model.lists, onAddList: addList)
            // A list entry is not run: its requirements say when it counts.
            if step.wrappedValue.kind != .blueprint, step.wrappedValue.kind != .listEntry {
                CharacterRuleStepConditionsSection(conditions: step.conditions)
                CharacterRuleStepLevelsSection(step: step)
            }
        }
    }

    /// A choice takes from a list Rule from now on; one without sub-steps gets the step that writes what it takes.
    private func addList(_ list: CharacterRuleTableChoice) {
        guard var step = draft.step else { return }
        step.tables.append(RuleStepTable(link: list.link))
        if step.name.isEmpty { step.name = list.name }
        draft.step = step
        if draft.title.isEmpty { draft.title = list.name }
        commit()
        if model.subSteps(of: stepId).isEmpty { model.addWrite(to: stepId, group: list.name) }
    }

    /// The typed part of the step. Not `Binding($draft.step)`: that one force-unwraps, and the fields read it once more
    /// after the step became plain text.
    private func step(or fallback: RuleStep) -> Binding<RuleStep> {
        Binding {
            draft.step ?? fallback
        } set: { step in
            if draft.step != nil { draft.step = step }
        }
    }

    /// The kind of the step; choosing one for plain text makes it a step, the values stay when the kind changes.
    private var kind: Binding<RuleStep.Kind?> {
        Binding {
            draft.step?.kind
        } set: { kind in
            guard let kind else {
                draft.step = nil
                return
            }
            var step = draft.step ?? RuleStep(kind: kind)
            step.kind = kind
            draft.step = step
        }
    }
}

/// Removes one row of a step's list. A button, as a row can only be swiped away in a list.
private struct CharacterRuleStepRemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label {
                Text("Remove", bundle: .module)
            } icon: {
                Image(systemName: "minus.circle")
            }
            .labelStyle(.iconOnly)
            .minimumHitArea()
        }
        .buttonStyle(.borderless)
    }
}

/// The fields of a step's kind.
private struct CharacterRuleStepFields: View {
    @Binding var step: RuleStep
    let tables: [CharacterRuleTableChoice]
    let lists: [CharacterRuleTableChoice]
    let onAddList: (CharacterRuleTableChoice) -> Void

    var body: some View {
        switch step.kind {
        case .choice:
            CharacterRuleChoiceFields(step: $step)
            CharacterRuleStepTablesSection(tables: $step.tables, choices: tables, lists: lists, onAddList: onAddList)
            CharacterRuleStepNamesSection(names: $step.options, title: Text("Options", bundle: .module))
        case .take:
            Section {
                CharacterRuleValueNameField(name: $step.name)
            }
            CharacterRuleStepTablesSection(tables: $step.tables, choices: tables)
            CharacterRuleStepNamesSection(names: $step.options, title: Text("Entries", bundle: .module))
        case .spread:
            Section {
                CharacterRuleStepNumber(value: $step.amount, title: Text("Points: \(step.amount)", bundle: .module))
                CharacterRuleStepNumber(value: $step.minimum, title: Text("At least: \(step.minimum)", bundle: .module))
                CharacterRuleStepNumber(value: $step.maximum, title: Text("At most: \(step.maximum)", bundle: .module))
            }
            CharacterRuleStepNamesSection(names: $step.options, title: Text("Values", bundle: .module))
        case .pool:
            Section {
                CharacterRuleStepNumber(value: $step.amount, title: Text("Points: \(step.amount)", bundle: .module))
            } footer: {
                Text("Each row of the Table is one value. Its text gives the limits, for example 4-8.", bundle: .module)
            }
            CharacterRuleStepTablesSection(tables: $step.tables, choices: tables)
        case .add:
            Section {
                CharacterRuleStepNumber(value: $step.amount, title: Text("Amount: \(step.amount)", bundle: .module))
            } footer: {
                Text("With several values, one of them gets the amount.", bundle: .module)
            }
            CharacterRuleStepNamesSection(names: $step.options, title: Text("Values", bundle: .module))
        case .set:
            Section {
                CharacterRuleValueNameField(name: $step.name)
                TextField(text: $step.expression) {
                    Text("Value", bundle: .module)
                }
            }
        case .formula:
            Section {
                CharacterRuleValueNameField(name: $step.name)
                TextField(text: $step.expression) {
                    Text("Expression, for example Body + Armor", bundle: .module)
                }
            }
        case .spend:
            Section {
                TextField(text: $step.name) {
                    Text("Name of the points", bundle: .module)
                }
            }
            CharacterRuleStepCostsSection(costs: $step.costs)
        case .blueprint:
            Section {
                Text(verbatim: LinkBuilder.labels(in: step.expression))
            } footer: {
                Text("Every new character of this Rule is a copy of it.", bundle: .module)
            }
        case .group:
            Section {
                Text("The conditions and levels hold for the steps under this one.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        case .listEntry:
            CharacterRuleStepRequirementsSection(requirements: $step.requirements)
        case .write:
            Section {
                TextField(text: $step.name) {
                    Text("Name of the group", bundle: .module)
                }
                TextField(text: $step.expression) {
                    Text("Line or calculation (empty: the rank)", bundle: .module)
                }
                .autocorrectionDisabled()
                TextField(text: $step.dice) {
                    Text("Die (optional)", bundle: .module)
                }
                .autocorrectionDisabled()
            } footer: {
                Text("Empty writes the rank of the entry. A name of a line writes it, for example ZB. A calculation like {Probe} + ZB takes the value the entry's line \"Probe\" names plus its ZB.", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleStepRequirementsSection: View {
    @Binding var requirements: [RuleStepRequirement]
    @State private var rowIds = DraftRowIds()

    var body: some View {
        Section {
            ForEach(rowIds.rows(count: requirements.count)) { row in
                HStack {
                    CharacterRuleStepRequirementRow(requirement: requirement(at: row.index))
                    CharacterRuleStepRemoveButton { remove(atOffsets: [row.index]) }
                }
            }
            .onDelete(perform: remove(atOffsets:))
            Button {
                requirements.append(RuleStepRequirement(name: requirements.last?.name ?? "", value: ""))
            } label: {
                Label {
                    Text("Add Requirement", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text("Who can take it", bundle: .module)
        } footer: {
            Text("One requirement that matches is enough; without any, anyone can take it. Other values of the entry are lines of its words, for example ZB: 0.", bundle: .module)
        }
    }

    private func remove(atOffsets offsets: IndexSet) {
        guard offsets.allSatisfy(requirements.indices.contains) else { return }
        rowIds.remove(atOffsets: offsets)
        requirements.remove(atOffsets: offsets)
    }

    private func requirement(at index: Int) -> Binding<RuleStepRequirement> {
        Binding {
            requirements.indices.contains(index) ? requirements[index] : RuleStepRequirement(name: "", value: "")
        } set: { requirement in
            if requirements.indices.contains(index) { requirements[index] = requirement }
        }
    }
}

private struct CharacterRuleStepRequirementRow: View {
    @Binding var requirement: RuleStepRequirement

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField(text: $requirement.name) {
                    Text("Name of the value", bundle: .module)
                }
                Text(verbatim: "=")
                    .foregroundStyle(.secondary)
                TextField(text: $requirement.value) {
                    Text("Value", bundle: .module)
                }
            }
            // Both are matched as typed; a corrected class name matches no Character.
            .autocorrectionDisabled()
            Stepper(value: $requirement.level, in: 1...CharacterRuleAction.largestLevel) {
                Text("From level: \(requirement.level)", bundle: .module)
            }
            Stepper(value: $requirement.rank, in: 1...RuleStepLines.largestNumber) {
                Text("Highest rank: \(requirement.rank)", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleValueNameField: View {
    @Binding var name: String

    var body: some View {
        TextField(text: $name) {
            Text("Name of the value", bundle: .module)
        }
    }
}

private struct CharacterRuleStepNumber: View {
    @Binding var value: Int
    let title: Text

    var body: some View {
        Stepper(value: $value, in: -RuleStepLines.largestNumber...RuleStepLines.largestNumber) {
            title
        }
    }
}

private struct CharacterRuleChoiceFields: View {
    @Binding var step: RuleStep

    var body: some View {
        Section {
            CharacterRuleValueNameField(name: $step.name)
            if step.countFrom.isEmpty, !step.sumsToLevel {
                Stepper(value: $step.count, in: 1...RuleStepLines.largestNumber) {
                    Text("How many: \(step.count)", bundle: .module)
                }
            }
            TextField(text: $step.countFrom) {
                Text("As many as points of this value (optional)", bundle: .module)
            }
            Toggle(isOn: $step.entriesAreValues) {
                Text("Each entry is a value with its rank", bundle: .module)
                Text("Every one chosen is an entry of the character, linked to the Table, with its rank as the number.", bundle: .module)
            }
            Toggle(isOn: $step.sumsToLevel) {
                Text("Levels add up to the character's level", bundle: .module)
            }
            Toggle(isOn: $step.isOptional) {
                Text("May be left open", bundle: .module)
            }
            TextField(text: $step.paidFrom) {
                Text("Paid from this value (optional)", bundle: .module)
            }
            if !step.paidFrom.isEmpty {
                TextField(text: $step.priceLine) {
                    Text("Line of the entry with its price", bundle: .module)
                }
            }
        }
    }
}

private struct CharacterRuleStepNamesSection: View {
    @Binding var names: [String]
    let title: Text
    @State private var rowIds = DraftRowIds()

    var body: some View {
        Section {
            ForEach(rowIds.rows(count: names.count)) { row in
                HStack {
                    TextField(text: name(at: row.index)) {
                        Text("Name", bundle: .module)
                    }
                    CharacterRuleStepRemoveButton { remove(atOffsets: [row.index]) }
                }
            }
            .onDelete(perform: remove(atOffsets:))
            Button {
                names.append("")
            } label: {
                Label {
                    Text("Add", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            title
        }
    }

    private func remove(atOffsets offsets: IndexSet) {
        guard offsets.allSatisfy(names.indices.contains) else { return }
        rowIds.remove(atOffsets: offsets)
        names.remove(atOffsets: offsets)
    }

    private func name(at index: Int) -> Binding<String> {
        Binding {
            names.indices.contains(index) ? names[index] : ""
        } set: { name in
            if names.indices.contains(index) { names[index] = name }
        }
    }
}

private struct CharacterRuleStepTablesSection: View {
    @Binding var tables: [RuleStepTable]
    let choices: [CharacterRuleTableChoice]
    /// The list Rules a choice can take from; empty for the other kinds.
    var lists: [CharacterRuleTableChoice] = []
    var onAddList: (CharacterRuleTableChoice) -> Void = { _ in }
    @State private var rowIds = DraftRowIds()

    var body: some View {
        Section {
            ForEach(rowIds.rows(count: tables.count)) { row in
                HStack {
                    CharacterRuleStepTableRow(table: table(at: row.index))
                    CharacterRuleStepRemoveButton { remove(atOffsets: [row.index]) }
                }
            }
            .onDelete(perform: remove(atOffsets:))
            if !choices.isEmpty {
                Menu {
                    ForEach(choices) { choice in
                        Button(choice.name) {
                            tables.append(RuleStepTable(link: choice.link))
                        }
                    }
                } label: {
                    Label {
                        Text("Add Table", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
            }
            if !lists.isEmpty {
                Menu {
                    ForEach(lists) { list in
                        Button(list.name) { onAddList(list) }
                    }
                } label: {
                    Label {
                        Text("Add List", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
            }
        } header: {
            Text("Tables", bundle: .module)
        }
    }

    private func remove(atOffsets offsets: IndexSet) {
        guard offsets.allSatisfy(tables.indices.contains) else { return }
        rowIds.remove(atOffsets: offsets)
        tables.remove(atOffsets: offsets)
    }

    private func table(at index: Int) -> Binding<RuleStepTable> {
        Binding {
            tables.indices.contains(index) ? tables[index] : RuleStepTable(link: "")
        } set: { table in
            if tables.indices.contains(index) { tables[index] = table }
        }
    }
}

/// A Table of a step with the case it counts in.
private struct CharacterRuleStepTableRow: View {
    @Binding var table: RuleStepTable

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: LinkBuilder.labels(in: table.link))
                .font(.headline)
            HStack {
                TextField(text: conditionPart(\.name)) {
                    Text("Only if this value…", bundle: .module)
                }
                TextField(text: conditionPart(\.value)) {
                    Text("…is this", bundle: .module)
                }
            }
            .font(.footnote)
        }
    }

    private func conditionPart(_ keyPath: WritableKeyPath<RuleStepCondition, String>) -> Binding<String> {
        Binding {
            table.condition?[keyPath: keyPath] ?? ""
        } set: { text in
            var condition = table.condition ?? RuleStepCondition(name: "", value: "")
            condition[keyPath: keyPath] = text
            table.condition = condition.name.isEmpty && condition.value.isEmpty ? nil : condition
        }
    }
}

private struct CharacterRuleStepCostsSection: View {
    @Binding var costs: [RuleStepCost]
    @State private var rowIds = DraftRowIds()

    var body: some View {
        Section {
            ForEach(rowIds.rows(count: costs.count)) { row in
                HStack(alignment: .top) {
                    CharacterRuleStepCostRow(cost: cost(at: row.index))
                    CharacterRuleStepRemoveButton { remove(atOffsets: [row.index]) }
                }
            }
            .onDelete(perform: remove(atOffsets:))
            Button {
                costs.append(RuleStepCost(name: "", cost: 1))
            } label: {
                Label {
                    Text("Add", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text("Costs", bundle: .module)
        } footer: {
            Text("Each purchase raises the value by one. A limit of 0 means no limit.", bundle: .module)
        }
    }

    private func remove(atOffsets offsets: IndexSet) {
        guard offsets.allSatisfy(costs.indices.contains) else { return }
        rowIds.remove(atOffsets: offsets)
        costs.remove(atOffsets: offsets)
    }

    private func cost(at index: Int) -> Binding<RuleStepCost> {
        Binding {
            costs.indices.contains(index) ? costs[index] : RuleStepCost(name: "", cost: 1)
        } set: { cost in
            if costs.indices.contains(index) { costs[index] = cost }
        }
    }
}

private struct CharacterRuleStepCostRow: View {
    @Binding var cost: RuleStepCost

    var body: some View {
        VStack(alignment: .leading) {
            TextField(text: $cost.name) {
                Text("Name of the value", bundle: .module)
            }
            Stepper(value: $cost.cost, in: 1...RuleStepLines.largestNumber) {
                Text("Cost: \(cost.cost)", bundle: .module)
            }
            Stepper(value: $cost.maximum, in: 0...RuleStepLines.largestNumber) {
                Text("Limit: \(cost.maximum)", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleStepConditionsSection: View {
    @Binding var conditions: [RuleStepCondition]
    @State private var rowIds = DraftRowIds()

    var body: some View {
        Section {
            ForEach(rowIds.rows(count: conditions.count)) { row in
                HStack {
                    CharacterRuleStepConditionRow(condition: condition(at: row.index))
                    CharacterRuleStepRemoveButton { remove(atOffsets: [row.index]) }
                }
            }
            .onDelete(perform: remove(atOffsets:))
            Button {
                conditions.append(RuleStepCondition(name: "", value: ""))
            } label: {
                Label {
                    Text("Add Condition", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text("Only if", bundle: .module)
        }
    }

    private func remove(atOffsets offsets: IndexSet) {
        guard offsets.allSatisfy(conditions.indices.contains) else { return }
        rowIds.remove(atOffsets: offsets)
        conditions.remove(atOffsets: offsets)
    }

    private func condition(at index: Int) -> Binding<RuleStepCondition> {
        Binding {
            conditions.indices.contains(index) ? conditions[index] : RuleStepCondition(name: "", value: "")
        } set: { condition in
            if conditions.indices.contains(index) { conditions[index] = condition }
        }
    }
}

private struct CharacterRuleStepConditionRow: View {
    @Binding var condition: RuleStepCondition

    var body: some View {
        HStack {
            TextField(text: $condition.name) {
                Text("Value", bundle: .module)
            }
            Picker(selection: $condition.comparison) {
                ForEach(RuleStepCondition.Comparison.allCases) { comparison in
                    Text(verbatim: comparison.sign).tag(comparison)
                }
            } label: {
                Text("Comparison", bundle: .module)
            }
            .labelsHidden()
            .fixedSize()
            TextField(text: $condition.value) {
                Text("…is this", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleStepLevelsSection: View {
    @Binding var step: RuleStep

    var body: some View {
        Section {
            Stepper(value: $step.fromLevel, in: 0...CharacterRuleAction.largestLevel) {
                Text("From level: \(step.fromLevel)", bundle: .module)
            }
            Stepper(value: $step.toLevel, in: 0...CharacterRuleAction.largestLevel) {
                Text("Up to level: \(step.toLevel)", bundle: .module)
            }
            Stepper(value: $step.everyLevels, in: 0...CharacterRuleAction.largestLevel) {
                Text("Every levels: \(step.everyLevels)", bundle: .module)
            }
        } header: {
            Text("Levels", bundle: .module)
        } footer: {
            Text("0 means no limit. Creation is level 1.", bundle: .module)
        }
    }
}

private struct CharacterRuleStepSubStepsSection: View {
    let model: CharacterRuleStepEditorModel
    let stepId: UUID
    let givesEntries: Bool
    let onAdd: () -> Void

    var body: some View {
        Section {
            ForEach(model.subSteps(of: stepId)) { step in
                NavigationLink {
                    CharacterRuleStepDetailView(model: model, stepId: step.id)
                } label: {
                    CharacterRuleStepRowView(row: CharacterRuleStepRow(step: step, depth: 0))
                }
            }
            Button(action: onAdd) {
                Label {
                    Text("Add Sub-Step", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        } header: {
            Text("Sub-Steps", bundle: .module)
        } footer: {
            if givesEntries {
                Text("Sub-steps run once for each entry that is chosen or taken; {entry} stands for its name.", bundle: .module)
            }
        }
    }
}

#endif
