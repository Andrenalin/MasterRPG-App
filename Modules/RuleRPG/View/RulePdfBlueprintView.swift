// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import SwiftUI

/// The Rules and Tables are saved: the editor of the blueprint, to be changed before the monsters are added as copies of it.
struct RulePdfBlueprintView: View {
    let model: RulePdfImportModel
    let characterRoot: CharacterRootModel
    let blueprintId: UUID

    @Environment(AppWindowSizeModel.self) private var appSizeModel
    @State private var isEditorOverlayShown = false

    var body: some View {
        characterRoot.viewController.detailEditorView(root: characterRoot, itemId: blueprintId)
            .environment(characterRoot)
            .safeAreaInset(edge: .bottom) {
                if !coversBar {
                    RulePdfBlueprintBar(model: model)
                }
            }
            .onPreferenceChange(EditorOverlayPresentedPreferenceKey.self) { isShown in
                isEditorOverlayShown = isShown
            }
    }

    /// On a compact screen the editor of the header or of an entry takes the room, also under the keyboard.
    private var coversBar: Bool {
        let editorModel = characterRoot.editControllable.editorModel
        let isEntryEditorShown = editorModel.sheetEditorModel.isEntryEditorPresented && !editorModel.deactivateEntryEditor
        return appSizeModel.mode == .compact && (isEditorOverlayShown || isEntryEditorShown)
    }
}

/// What the screen is for, and how the import goes on.
private struct RulePdfBlueprintBar: View {
    let model: RulePdfImportModel

    var body: some View {
        VStack {
            Text(
                "Monsters found: \(model.findings.characters). Each one becomes a copy of this blueprint with the values of its stat block. Change the blueprint first, then add them.",
                bundle: .module
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            // One above the other: side by side the longer languages are cut off on a small screen.
            Button {
                model.addMonsters()
            } label: {
                Text("Add Monsters", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                model.skipMonsters()
            } label: {
                Text("Skip Monsters", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .scenePadding()
        .background(.bar)
    }
}

#endif
