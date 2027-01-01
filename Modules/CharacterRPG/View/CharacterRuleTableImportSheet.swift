// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI
import TableRPG

/// "New Rules from Table…": the Table is chosen in the list of the Tables; the review shows rows with the fields found in
/// them marked, which of them the Rules get, and takes further ones.
public struct CharacterRuleListImportSheet: View {
    public init(characterRoot: CharacterRootModel) {
        self.characterRoot = characterRoot
    }

    private let characterRoot: CharacterRootModel

    @State private var model: CharacterRuleTableImportModel?
    @State private var selection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    public var body: some View {
        Group {
            if let model {
                if model.tableId == nil {
                    CharacterRuleTablePickerView(tableRoot: characterRoot.tableRoot, selection: selection)
                } else {
                    CharacterRuleTableReviewView(model: model)
                }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard model == nil else { return }
            model = characterRoot.listImportModel()
        }
        .onChange(of: selection.itemId) {
            guard let itemId = selection.itemId else { return }
            selection.resetSelection(itemId: nil, entryId: nil)
            model?.tableId = itemId
        }
    }
}

private struct CharacterRuleTablePickerView: View {
    let tableRoot: TableRootModel
    let selection: ItemSelectionModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ManagedNavigationStack(name: "CharacterRuleTablePicker") {
            tableRoot.viewController.linkListView(type: .selectionPanel, itemSelectionModel: selection)
                .navigationTitle(Text("Choose a Table", bundle: .module))
                .navigationBarTitleDisplayModeAll(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                }
        }
    }
}

private struct CharacterRuleTableReviewView: View {
    @Bindable var model: CharacterRuleTableImportModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        Button {
                            model.tableId = nil
                        } label: {
                            Text(verbatim: model.tableName)
                        }
                    } label: {
                        Text("Table", bundle: .module)
                    }
                } footer: {
                    Text("Each row becomes a Rule with its values, in a folder named after the Table. A list Rule of that name on the top level links them all.", bundle: .module)
                }
                if !model.examples.isEmpty {
                    CharacterRuleExamplesSection(model: model)
                }
                CharacterRuleTableFieldsSection(model: model)
                if !model.classes.isEmpty, model.fields.contains(where: { $0.id == CharacterRuleTableScan.classId && $0.isOn }) {
                    CharacterRuleListClassSection(classes: $model.classes, isOneTable: true, showsValueName: false)
                }
                Section {
                    Text("\(model.entryCount) new entries", bundle: .module)
                } footer: {
                    if model.hasKnownRows {
                        Text("Rows that the list of this name already has are left as they are. To make them again, delete that list and its folder first.", bundle: .module)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("New Rules from Table", bundle: .module))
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

private struct CharacterRuleExamplesSection: View {
    let model: CharacterRuleTableImportModel

    var body: some View {
        Section {
            ForEach(model.examples) { example in
                VStack(alignment: .leading) {
                    Text(verbatim: example.name)
                        .font(.headline)
                    Text(CharacterRuleHighlight.text(of: example.content, fields: model.fields))
                        .font(.callout)
                        .lineLimit(8)
                }
            }
        } header: {
            Text("Examples", bundle: .module)
        } footer: {
            Text("The marked words are the values found. Each color belongs to one of the values below.", bundle: .module)
        }
    }
}

/// The fields to check, and the two inputs that add one the scan did not find.
private struct CharacterRuleTableFieldsSection: View {
    @Bindable var model: CharacterRuleTableImportModel

    @State private var name = ""
    @State private var value = ""

    var body: some View {
        Section {
            ForEach($model.fields) { $field in
                CharacterRuleTableFieldRow(field: $field, color: CharacterRuleHighlight.color(of: field.id, in: model.fields))
            }
        } header: {
            Text("Values", bundle: .module)
        } footer: {
            Text("Each checked value becomes a value step of its Rule. You can change its name.", bundle: .module)
        }
        Section {
            TextField(text: $name) {
                Text("Name of the value", bundle: .module)
            }
            .autocorrectionDisabled()
            TextField(text: $value) {
                Text("Value for all rows (optional)", bundle: .module)
            }
            .autocorrectionDisabled()
            Button {
                model.addField(name: name, value: value)
                name = ""
                value = ""
            } label: {
                Label {
                    Text("Add Value", bundle: .module)
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .disabled(CharacterRuleTableScan.cleanName(name).isEmpty)
        } header: {
            Text("Own Value", bundle: .module)
        } footer: {
            Text("Without a value for all rows, each row is searched for the name. A row without it gets the step empty.", bundle: .module)
        }
    }
}

private struct CharacterRuleTableFieldRow: View {
    @Binding var field: CharacterRuleTableScan.Field
    let color: Color?

    var body: some View {
        HStack {
            Button {
                field.isOn.toggle()
            } label: {
                Image(systemName: field.isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(color ?? .secondary)
                    .minimumHitArea()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Keep this value", bundle: .module))
            .accessibilityValue(Text(verbatim: field.name))
            .accessibilityAddTraits(field.isOn ? .isSelected : [])
            VStack(alignment: .leading) {
                TextField(text: $field.name) {
                    Text("Name of the value", bundle: .module)
                }
                .autocorrectionDisabled()
                Group {
                    if field.isOwn, field.fixedValue.isEmpty {
                        Text("Your value, searched in each row", bundle: .module)
                    } else if field.isOwn {
                        Text("Your value: “\(field.fixedValue)”", bundle: .module)
                    } else if field.name.isEmpty {
                        Text("Without a name in the Table, for example “\(field.example)”. Type a name to keep it.", bundle: .module)
                    } else {
                        Text("\(field.count) rows, for example “\(field.example)”", bundle: .module)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            }
        }
    }
}

/// Marks in the text of a Table row where its fields stand, each in its color.
enum CharacterRuleHighlight {
    /// Fields follow each other in this order, so neighbours are kept apart in hue.
    private static let palette: [Color] = [.blue, .orange, .green, .purple, .yellow, .teal, .pink, .brown, .indigo, .mint, .red]

    /// The color of the field `id`; `nil` when it is not checked.
    static func color(of id: String, in fields: [CharacterRuleTableScan.Field]) -> Color? {
        guard let index = fields.firstIndex(where: { $0.id == id }), fields[index].isOn else { return nil }
        return palette[index % palette.count]
    }

    /// - Parameter content: the text of a row as `CharacterRuleTableScan.plain` gives it.
    static func text(of content: String, fields: [CharacterRuleTableScan.Field]) -> AttributedString {
        var text = AttributedString(content)
        for mark in CharacterRuleTableScan.marks(in: content) {
            guard let color = color(of: mark.field, in: fields), let range = Range(mark.range, in: text) else { continue }
            text[range].backgroundColor = color.opacity(0.35)
        }
        return text
    }
}

#endif
