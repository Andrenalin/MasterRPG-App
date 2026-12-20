// @copyright André Trettin

#if os(iOS)
import CoreRPG
import SwiftUI

/// A second toolbar in liquid glass above the bottom bar, for the phone, where the navigation bar and the bottom bar have no room
/// for everything: the scale toggle first, the Apple Pencil, the 3D scene, and the actions of the type being drawn (undo, redo and
/// the pin selection after redo and the menu of a wall, door or window). The entries and the scan stay in the navigation bar, the
/// display mode menu, the Draw menu and the 3D view in the bottom bar. Scrolls when the buttons do not fit, as with a large Dynamic Type size.
struct EditToolBarActionBarView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    /// The wall, door or window being edited, `nil` for a room or none.
    let structure: MapEntryModel?
    @Binding var hideScales: Bool
    @Binding var showPinSelection: Bool
    @Binding var showPhotoPinSelection: Bool
    let photoSelection: ItemSelectionModel
    /// The namespace the pin selection zooms out of.
    let pinSpace: Namespace.ID

    var body: some View {
        let buttons = EditToolBarActionButtonsView(
            mapEditController: mapEditController,
            editorModel: editorModel,
            structure: structure,
            hideScales: $hideScales,
            showPinSelection: $showPinSelection,
            showPhotoPinSelection: $showPhotoPinSelection,
            photoSelection: photoSelection,
            pinSpace: pinSpace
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
            .buttonStyle(EditToolBarActionButtonStyle())
            // The divider and the scroll view would otherwise take all the height they are offered.
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal)
    }
}

/// An icon button with the height and the tap area of a button of the toolbars: the plain borderless button is tappable on its
/// icon only, which is about 20 points.
private struct EditToolBarActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EditToolBarActionButtonLabelView(configuration: configuration)
    }
}

private struct EditToolBarActionButtonLabelView: View {
    let configuration: ButtonStyleConfiguration

    @ScaledMetric private var height: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.4)
    }
}

private struct EditToolBarActionButtonsView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let structure: MapEntryModel?
    @Binding var hideScales: Bool
    @Binding var showPinSelection: Bool
    @Binding var showPhotoPinSelection: Bool
    let photoSelection: ItemSelectionModel
    let pinSpace: Namespace.ID

    var body: some View {
        HStack {
            EditToolBarViewModifierHideScaleButtonView(hideCloseButton: editorModel.hideCloseButton, hideScales: $hideScales)
                .frame(maxWidth: .infinity)

            // The 3D views are read-only: the edit tools wait in the 2D editor.
            if editorModel.canDrawWithPencil, !editorModel.isCanvasCovered {
                EditToolBarViewModifierPencilDrawButtonView(editorModel: editorModel, highlightsWithTint: true)
                    .frame(maxWidth: .infinity)
            }

            EditToolBarViewModifierToggleSceneButtonView(
                mapEditController: mapEditController,
                editorModel: editorModel
            )
            .frame(maxWidth: .infinity)

            if !editorModel.isCanvasCovered {
                Divider()

                EditToolBarViewModifierUndoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    .frame(maxWidth: .infinity)
                EditToolBarViewModifierRedoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    .frame(maxWidth: .infinity)
            }

            // The pins of the 3D table are the editor's own: a pin chosen there stands on the table at once.
            if !editorModel.isSceneShown {
                EditToolBarViewModifierShowPinSelectionButtonView(
                    showPinSelection: $showPinSelection,
                    showPhotoPinSelection: $showPhotoPinSelection,
                    photoSelection: photoSelection
                )
                .matchedTransitionSource(id: "pin", in: pinSpace)
                .frame(maxWidth: .infinity)
            }

            if !editorModel.isCanvasCovered, editorModel.canEditRoomOutline, let structure {
                EditToolBarViewModifierStructureMenuView(editorModel: editorModel, entry: structure)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
#endif
