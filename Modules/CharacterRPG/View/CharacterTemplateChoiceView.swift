// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The reference Character of an import from a PDF that makes Characters from stat blocks (Adventure, Rule): the Characters
/// are read into its structure. It is optional; the choice is made in the list of the Characters.
public struct CharacterTemplateChoiceView: View {
    /// - Parameters:
    ///   - name: the name of the chosen Character, empty when none is chosen.
    ///   - onChoose: the chosen Character, or `nil` when the choice is taken back.
    public init(root: CharacterRootModel, name: String, onChoose: @escaping (UUID?) -> Void) {
        self.root = root
        self.name = name
        self.onChoose = onChoose
    }

    private let root: CharacterRootModel
    private let name: String
    private let onChoose: (UUID?) -> Void

    @State private var isChoosing = false
    @State private var selection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    public var body: some View {
        VStack {
            CharacterTemplateRow(
                name: name, label: Text("Template", bundle: .module), removeLabel: Text("Remove Template", bundle: .module),
                onChoose: { isChoosing = true }, onClear: { onChoose(nil) }
            )
            Text(
                "The Characters made from stat blocks are read into the structure of the Character you choose: its entry names, groups, links and dice, as in New Character from PDF.",
                bundle: .module
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sizedSheet(isPresented: $isChoosing, idealSize: .pickerSheet) {
            CharacterTemplatePickerView(root: root, selection: selection) { isChoosing = false }
        }
        .onChange(of: selection.itemId) {
            guard let itemId = selection.itemId else { return }
            selection.resetSelection(itemId: nil, entryId: nil)
            onChoose(itemId)
            isChoosing = false
        }
    }
}

/// The filled character sheet among the PDFs whose groups the Characters made from stat blocks get, where there is no
/// reference Character.
public struct CharacterSheetChoiceView: View {
    /// - Parameters:
    ///   - name: the name of the chosen PDF, empty when none is chosen.
    ///   - onChoose: the chosen PDF, or `nil` when the choice is taken back.
    public init(root: CharacterRootModel, name: String, onChoose: @escaping (UUID?) -> Void) {
        self.root = root
        self.name = name
        self.onChoose = onChoose
    }

    private let root: CharacterRootModel
    private let name: String
    private let onChoose: (UUID?) -> Void

    @State private var isChoosing = false

    public var body: some View {
        CharacterTemplateRow(
            name: name, label: Text("Character Sheet", bundle: .module),
            removeLabel: Text("Remove Character Sheet", bundle: .module),
            onChoose: { isChoosing = true }, onClear: { onChoose(nil) }
        )
        .sizedSheet(isPresented: $isChoosing, idealSize: .pickerSheet) {
            ManagedNavigationStack(name: "CharacterSheetPicker") {
                CharacterRuleSheetList(characterRoot: root) { pdfId in
                    onChoose(pdfId)
                    isChoosing = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            isChoosing = false
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                }
            }
        }
    }
}

/// A choice: its name (or "None") opens it, the button next to it takes it back.
private struct CharacterTemplateRow: View {
    let name: String
    let label: Text
    let removeLabel: Text
    let onChoose: () -> Void
    let onClear: () -> Void

    var body: some View {
        LabeledContent {
            HStack {
                Button {
                    onChoose()
                } label: {
                    if name.isEmpty {
                        Text("None", bundle: .module)
                    } else {
                        Text(verbatim: name)
                    }
                }
                if !name.isEmpty {
                    Button {
                        onClear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(removeLabel)
                }
            }
        } label: {
            label
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

/// The list of the Characters to choose the reference Character from.
private struct CharacterTemplatePickerView: View {
    let root: CharacterRootModel
    let selection: ItemSelectionModel
    let onCancel: () -> Void

    var body: some View {
        ManagedNavigationStack(name: "CharacterTemplatePicker") {
            root.viewController.linkListView(type: .selection, itemSelectionModel: selection)
                .navigationTitle(Text("Choose a Template", bundle: .module))
                .navigationBarTitleDisplayModeAll(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            onCancel()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                }
        }
    }
}

#endif
