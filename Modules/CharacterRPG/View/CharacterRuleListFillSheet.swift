// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// "Fill from Table…" of a list Rule, for the screens of the Rule module.
public struct CharacterRuleListFillSheet: View {
    public init(characterRoot: CharacterRootModel, ruleId: UUID) {
        self.characterRoot = characterRoot
        self.ruleId = ruleId
    }

    private let characterRoot: CharacterRootModel
    private let ruleId: UUID

    public var body: some View {
        CharacterRuleListSheet { characterRoot.listFillModel(for: ruleId) }
    }
}

private struct CharacterRuleListSheet: View {
    let makeModel: () -> CharacterRuleListFillModel?

    @State private var model: CharacterRuleListFillModel?

    var body: some View {
        Group {
            if let model {
                CharacterRuleListReviewView(model: model)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard model == nil else { return }
            model = makeModel()
        }
    }
}

private struct CharacterRuleListReviewView: View {
    @Bindable var model: CharacterRuleListFillModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                CharacterRuleListTableSection(model: model)
                CharacterRuleListReviewSections(model: model)
                if !model.selection.isEmpty {
                    Section {
                        Text("\(model.entryCount) new entries", bundle: .module)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Fill from Table", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.fill()
                        dismiss()
                    } label: {
                        Text("Add", bundle: .module)
                    }
                    .disabled(model.entryCount == 0)
                }
            }
        }
    }
}

/// What the class names of the chosen Tables mean and which of their values the entries get.
private struct CharacterRuleListReviewSections: View {
    @Bindable var model: CharacterRuleListFillModel

    var body: some View {
        if !model.classes.isEmpty {
            CharacterRuleListClassSection(classes: $model.classes, isOneTable: model.selection.count <= 1)
        }
        if !model.columns.isEmpty {
            Section {
                ForEach($model.columns) { $column in
                    CharacterRuleListColumnRow(column: $column)
                }
            } header: {
                Text("Values", bundle: .module)
            } footer: {
                Text("Each value that is switched on becomes a line of its entry. A level-up step can write it into the character.", bundle: .module)
            }
        }
    }
}

/// What the class names of Table rows stand for.
struct CharacterRuleListClassSection: View {
    @Binding var classes: [CharacterRuleListFill.ClassName]
    var isOneTable: Bool
    /// `false` where the name of the value is set elsewhere.
    var showsValueName = true

    var body: some View {
        Section {
            ForEach($classes) { $name in
                CharacterRuleListClassRow(name: $name, showsValueName: showsValueName)
            }
        } header: {
            isOneTable ? Text("Classes in this Table", bundle: .module) : Text("Classes in these Tables", bundle: .module)
        } footer: {
            if showsValueName {
                Text("Say for each short name which value of a character holds it, and what it says there.", bundle: .module)
            } else {
                Text("Say for each short name what it says in the character.", bundle: .module)
            }
        }
    }
}

/// The step of a PDF import that asks which of its Tables become list Rules and how their entries are written onto a
/// Character.
public struct CharacterRuleListImportChoiceView: View {
    public init(choice: CharacterRuleListImportChoice, characterRoot: CharacterRootModel?) {
        self.choice = choice
        self.characterRoot = characterRoot
    }

    @Bindable private var choice: CharacterRuleListImportChoice
    private let characterRoot: CharacterRootModel?

    public var body: some View {
        Form {
            CharacterRuleListCandidatesSection(choice: choice)
            CharacterRuleListReviewSections(model: choice.model)
            // Only talents, spells, weapons and armor are written onto a Character in a way of their own.
            let planned = choice.selection.sorted().filter { choice.plan(of: $0).kind != .other }
            if !planned.isEmpty, let characterRoot {
                CharacterRuleSheetPickerSection(characterRoot: characterRoot, hints: $choice.hints)
                ForEach(planned, id: \.self) { index in
                    Section {
                        CharacterRuleListPlanFields(plan: Binding(
                            get: { choice.plan(of: index) },
                            set: { choice.changedPlans[index] = $0 }
                        ))
                    } header: {
                        Text("\(choice.candidates[index].name) on a character", bundle: .module)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The Tables that were proposed and those the user added, and the way to all others.
private struct CharacterRuleListCandidatesSection: View {
    let choice: CharacterRuleListImportChoice

    var body: some View {
        Section {
            ForEach(choice.candidates.indices.filter { choice.suggested.contains($0) || choice.selection.contains($0) }, id: \.self) { index in
                Toggle(isOn: Binding(
                    get: { choice.selection.contains(index) },
                    set: { isOn in
                        if isOn { choice.selection.insert(index) } else { choice.selection.remove(index) }
                    }
                )) {
                    Text(verbatim: choice.candidates[index].name)
                    Text("Page \(choice.candidates[index].page), \(choice.candidates[index].rows.count) entries", bundle: .module)
                }
            }
            NavigationLink {
                CharacterRuleListTablePicker(model: choice.model)
            } label: {
                LabeledContent {
                    Text(choice.candidates.count, format: .number)
                } label: {
                    Text("All Tables", bundle: .module)
                }
            }
        } header: {
            Text("Rules from Tables", bundle: .module)
        } footer: {
            Text("Each ticked Table also becomes a Rule that lists its rows, for characters to take talents, spells or equipment from. The Tables named in the rules for new characters and level-up are ticked.", bundle: .module)
        }
    }
}

private struct CharacterRuleListTableSection: View {
    @Bindable var model: CharacterRuleListFillModel

    var body: some View {
        Section {
            Picker(selection: $model.tableId) {
                Text("None", bundle: .module).tag(UUID?.none)
                ForEach(model.tables) { table in
                    Text(verbatim: table.name).tag(Optional(table.id))
                }
            } label: {
                Text("Table", bundle: .module)
            }
        } footer: {
            Text("Each row becomes an entry of this list, with a link to the row.", bundle: .module)
        }
    }
}

/// The Tables to choose from, several at once.
private struct CharacterRuleListTablePicker: View {
    @Bindable var model: CharacterRuleListFillModel

    @State private var search = ""

    var body: some View {
        List(model.tables.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { table in
            Button {
                model.selection.formSymmetricDifference([table.id])
            } label: {
                HStack {
                    Text(verbatim: table.name)
                        .foregroundStyle(.primary)
                    Spacer()
                    if model.selection.contains(table.id) {
                        Image(systemName: "checkmark")
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.selection.contains(table.id) ? .isSelected : [])
        }
        .searchable(text: $search)
        .navigationTitle(Text("Tables", bundle: .module))
        .navigationBarTitleDisplayModeAll(.inline)
    }
}

private struct CharacterRuleListClassRow: View {
    @Binding var name: CharacterRuleListFill.ClassName
    var showsValueName = true

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: name.short)
                .font(.headline)
            HStack {
                if showsValueName {
                    TextField(text: $name.valueName) {
                        Text("Name of the value", bundle: .module)
                    }
                }
                Text(verbatim: "=")
                    .foregroundStyle(.secondary)
                TextField(text: $name.value) {
                    Text("Value", bundle: .module)
                }
            }
            // Both are matched as typed; a corrected class name matches no Character.
            .autocorrectionDisabled()
        }
    }
}

private struct CharacterRuleListColumnRow: View {
    @Binding var column: CharacterRuleRowValues.Column

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField(text: $column.name) {
                    Text("Name of the value", bundle: .module)
                }
                .autocorrectionDisabled()
                Toggle(isOn: $column.isOn) {
                    Text("Keep this value", bundle: .module)
                }
                .labelsHidden()
            }
            Group {
                if column.found.isEmpty {
                    Text("Without a name in the Table, for example “\(column.example)”. Type a name to keep it.", bundle: .module)
                } else {
                    Text("\(column.count) rows, for example “\(column.example)”", bundle: .module)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

extension CharacterRootModel {
    /// `nil` without the module that hands in the Rules.
    @MainActor
    func listFillModel(for ruleId: UUID) -> CharacterRuleListFillModel? {
        listSteps().map { steps in
            let model = CharacterRuleListFillModel(ruleId: ruleId, tables: tableChoices(), steps: steps)
            model.classOptions = classOptions()
            return model
        }
    }

    /// `nil` without the module that hands in the Rules.
    @MainActor
    func listImportModel() -> CharacterRuleTableImportModel? {
        listSteps().map { steps in
            let model = CharacterRuleTableImportModel(tables: tableChoices(), steps: steps)
            model.classOptions = classOptions()
            return model
        }
    }

    /// The classes, schools and peoples the creation and level-up Rules choose.
    @MainActor
    private func classOptions() -> [CharacterRuleListFill.ClassOption] {
        guard let ruleProvider else { return [] }
        return classOptions(of: (ruleProvider.creationRules() + ruleProvider.levelUpRules())
            .compactMap { ruleProvider.creationRule($0.id) })
    }

    @MainActor
    func classOptions(of rules: [CharacterCreationRule]) -> [CharacterRuleListFill.ClassOption] {
        rules.flatMap { rule in
            let tables = ruleTables(of: rule)
            return CharacterRuleSheetRewrite.classOptions(of: rule.steps) { link in
                let key = CharacterRuleTable.key(of: link)
                return tables.first { CharacterRuleTable.key(of: $0.link) == key }
                    .map { CharacterRuleRun.rows(of: $0).map { $0.value.withoutLink() } } ?? []
            }
        }
    }

    @MainActor
    private func listSteps() -> CharacterRuleListSteps? {
        guard let ruleProvider else { return nil }
        return CharacterRuleListSteps(
            table: { [weak self] choice in self?.ruleTable(choice.id, link: choice.link) },
            rule: { ruleProvider.creationRule($0) },
            save: { ruleProvider.saveSteps($0, ruleId: $1) },
            lists: { ruleProvider.lists() },
            importTable: { ruleProvider.importTable($0) }
        )
    }
}

#endif
