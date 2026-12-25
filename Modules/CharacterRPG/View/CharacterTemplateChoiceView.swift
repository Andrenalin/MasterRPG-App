// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The reference Character of an import from a PDF that makes Characters from stat blocks (Adventure, Rule): the Characters
/// are read into its structure. It is optional; the choice is made in the list of the Characters.
public struct CharacterTemplateChoiceView: View {
    /// - Parameters:
    ///   - name: the name of the chosen Character, empty when none is chosen.
    ///   - note: what the template is used for, in place of the words about an import from a PDF.
    ///   - onChoose: the chosen Character, or `nil` when the choice is taken back.
    public init(root: CharacterRootModel, name: String, note: Text? = nil, onChoose: @escaping (UUID?) -> Void) {
        self.root = root
        self.name = name
        self.note = note ?? Text(
            "The Characters made from stat blocks are read into the structure of the Character you choose: its entry names, groups, links and dice, as in New Character from PDF.",
            bundle: .module
        )
        self.onChoose = onChoose
    }

    private let root: CharacterRootModel
    private let name: String
    private let note: Text
    private let onChoose: (UUID?) -> Void

    @State private var isChoosing = false
    @State private var selection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    public var body: some View {
        VStack {
            CharacterTemplateRow(name: name, onChoose: { isChoosing = true }, onClear: { onChoose(nil) })
            note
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

/// The template: its name (or "None") opens the choice, the button next to it takes the choice back.
private struct CharacterTemplateRow: View {
    let name: String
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
                    .accessibilityLabel(Text("Remove Template", bundle: .module))
                }
            }
        } label: {
            Text("Template", bundle: .module)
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
