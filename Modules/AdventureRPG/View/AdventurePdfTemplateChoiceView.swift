// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import SwiftUI

/// The reference Character of the preparation screen: the Characters made from the stat blocks are read into its structure.
/// It is optional; the choice is made in the list of the Characters.
struct AdventurePdfTemplateChoiceView: View {
    let model: AdventurePdfImportModel
    let root: AdventureRootModel

    @State private var isChoosing = false
    @State private var selection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    var body: some View {
        VStack {
            AdventurePdfTemplateRow(
                name: model.templateName,
                onChoose: { isChoosing = true },
                onClear: { model.chooseTemplate(nil) }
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
            AdventurePdfTemplatePickerView(root: root, selection: selection) { isChoosing = false }
        }
        .onChange(of: selection.itemId) {
            guard let itemId = selection.itemId else { return }
            selection.resetSelection(itemId: nil, entryId: nil)
            model.chooseTemplate(itemId)
            isChoosing = false
        }
    }
}

/// The template: its name (or "None") opens the choice, the button next to it takes the choice back.
struct AdventurePdfTemplateRow: View {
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
struct AdventurePdfTemplatePickerView: View {
    let root: AdventureRootModel
    let selection: ItemSelectionModel
    let onCancel: () -> Void

    var body: some View {
        ManagedNavigationStack(name: "AdventurePdfTemplatePicker") {
            root.characterRoot.viewController.linkListView(type: .selection, itemSelectionModel: selection)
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
