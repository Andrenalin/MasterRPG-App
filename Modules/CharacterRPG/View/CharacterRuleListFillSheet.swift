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

/// "New Rules from Tables…": a list Rule for each chosen Table.
public struct CharacterRuleListImportSheet: View {
    public init(characterRoot: CharacterRootModel) {
        self.characterRoot = characterRoot
    }

    private let characterRoot: CharacterRootModel

    public var body: some View {
        CharacterRuleListSheet { characterRoot.listImportModel() }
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
                if model.ruleId == nil {
                    CharacterRuleListTablesSection(model: model)
                } else {
                    CharacterRuleListTableSection(model: model)
                }
                CharacterRuleListReviewSections(model: model)
                if !model.selection.isEmpty {
                    Section {
                        Text("\(model.entryCount) new entries", bundle: .module)
                        if model.ruleId == nil {
                            Text("In \(model.ruleCount) Rules", bundle: .module)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(model.ruleId == nil ? Text("New Rules from Tables", bundle: .module) : Text("Fill from Table", bundle: .module))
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
            Section {
                ForEach($model.classes) { $name in
                    CharacterRuleListClassRow(name: $name)
                }
            } header: {
                model.ruleId == nil ? Text("Classes in these Tables", bundle: .module) : Text("Classes in this Table", bundle: .module)
            } footer: {
                Text("Say for each short name which value of a character holds it, and what it says there.", bundle: .module)
            }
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

/// The step of a PDF import that asks which of its Tables become list Rules.
public struct CharacterRuleListImportChoiceView: View {
    public init(choice: CharacterRuleListImportChoice) {
        self.choice = choice
    }

    private let choice: CharacterRuleListImportChoice

    public var body: some View {
        Form {
            CharacterRuleListCandidatesSection(choice: choice)
            CharacterRuleListReviewSections(model: choice.model)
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

private struct CharacterRuleListTablesSection: View {
    let model: CharacterRuleListFillModel

    var body: some View {
        Section {
            NavigationLink {
                CharacterRuleListTablePicker(model: model)
            } label: {
                LabeledContent {
                    Text(model.selection.count, format: .number)
                } label: {
                    Text("Tables", bundle: .module)
                }
            }
        } footer: {
            Text("Each Table becomes a Rule of its name, each row an entry with a link to it. A list of that name gets the new entries.", bundle: .module)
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

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: name.short)
                .font(.headline)
            HStack {
                TextField(text: $name.valueName) {
                    Text("Name of the value", bundle: .module)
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
        listSteps().map { CharacterRuleListFillModel(ruleId: ruleId, tables: tableChoices(), steps: $0) }
    }

    /// `nil` without the module that hands in the Rules.
    @MainActor
    func listImportModel() -> CharacterRuleListFillModel? {
        listSteps().map { CharacterRuleListFillModel(ruleId: nil, tables: tableChoices(), steps: $0) }
    }

    @MainActor
    private func listSteps() -> CharacterRuleListSteps? {
        guard let ruleProvider else { return nil }
        return CharacterRuleListSteps(
            table: { [weak self] choice in self?.ruleTable(choice.id, link: choice.link) },
            rule: { ruleProvider.creationRule($0) },
            save: { ruleProvider.saveSteps($0, ruleId: $1) },
            lists: { ruleProvider.lists() },
            create: { ruleProvider.createList(name: $0) }
        )
    }
}

#endif
