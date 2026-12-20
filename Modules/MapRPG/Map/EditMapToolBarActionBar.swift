// @copyright André Trettin

#if os(iOS)
import CoreRPG
import SwiftUI

/// A second toolbar in liquid glass above the bottom bar, for the phone, where the navigation bar and the bottom bar have no room
/// for everything: the viewer actions (3D view, 3D scene, display mode) and the actions of the type being drawn (undo, redo and the
/// menu of a wall, door or window). The entries and the scan stay in the navigation bar. Scrolls when the buttons do not fit, as
/// with a large Dynamic Type size.
struct EditToolBarActionBarView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    /// The wall, door or window being edited, `nil` for a room or none.
    let structure: MapEntryModel?
    let displayModeAccessibilityValue: Text

    var body: some View {
        let buttons = EditToolBarActionButtonsView(
            mapEditController: mapEditController,
            editorModel: editorModel,
            structure: structure,
            displayModeAccessibilityValue: displayModeAccessibilityValue
        )
        GlassEffectContainerView {
            ViewThatFits(in: .horizontal) {
                buttons
                ScrollView(.horizontal) {
                    buttons
                }
                .scrollIndicators(.hidden)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .controlSize(.large)
            // The divider and the scroll view would otherwise take all the height they are offered.
            .fixedSize(horizontal: false, vertical: true)
            .padding()
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal)
    }
}

private struct EditToolBarActionButtonsView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let structure: MapEntryModel?
    let displayModeAccessibilityValue: Text

    var body: some View {
        HStack {
            EditToolBarViewModifierToggleTablePreviewButtonView(
                mapEditController: mapEditController,
                editorModel: editorModel
            )
            .frame(maxWidth: .infinity)

            EditToolBarViewModifierToggleSceneButtonView(
                mapEditController: mapEditController,
                editorModel: editorModel
            )
            .frame(maxWidth: .infinity)

            EditToolBarViewModifierToggleDisplayModeButtonView(
                editorModel: editorModel,
                displayModeAccessibilityValue: displayModeAccessibilityValue
            )
            .frame(maxWidth: .infinity)

            // The 3D views are read-only: the edit tools wait in the 2D editor.
            if !editorModel.isCanvasCovered {
                Divider()

                EditToolBarViewModifierUndoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    .frame(maxWidth: .infinity)
                EditToolBarViewModifierRedoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    .frame(maxWidth: .infinity)

                if editorModel.canEditRoomOutline, let structure {
                    EditToolBarViewModifierStructureMenuView(editorModel: editorModel, entry: structure)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
#endif
