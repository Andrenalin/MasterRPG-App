// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI
import CharacterRPG
import TipKit

// MARK: - Extracted subviews (CODE_AUDIT §8.3)
//
// Each gives SwiftUI its own diffing boundary, instead of the previous computed
// `some View` properties on `EditToolBarViewModifier` itself that all re-evaluated whenever
// any part of the modifier's body did. Split out of EditMapToolBar.swift — see CODE_AUDIT §9.13.

struct EditToolBarViewModifierNextEntryButtonView: View {
    let isTileEditor: Bool
    let canIncrease: Bool
    /// The room detection is running; the rooms are not stepped through meanwhile.
    var isLocked = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            let symbolName = canIncrease ? "forward" : "plus"
            Image(systemName: symbolName)
                .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
                .accessibilityLabel(Text("Next Entry", bundle: .module))
        }
        .disabled(isTileEditor || isLocked)
    }
}

struct EditToolBarViewModifierPreviousEntryButtonView: View {
    let isTileEditor: Bool
    /// The room detection is running; the rooms are not stepped through meanwhile.
    var isLocked = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            let symbolName = "backward"
            Image(systemName: symbolName)
                .accessibilityLabel(Text("Previous Entry", bundle: .module))
        }
        .disabled(isTileEditor || isLocked)
    }
}

struct EditToolBarViewModifierCloseButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    @Binding var exitReady: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(ScenesManager.self) private var scenesManager

    @ViewBuilder
    var body: some View {
        if !editorModel.hideCloseButton {
            Button {
                exitReady = true
                mapEditController.commitChanges(editorModel: editorModel)
#if os(macOS) || os(visionOS)
                scenesManager.dismissWindow(.mapEditor)
#else
                dismiss()
#endif
            } label: {
                let symbolName = "checkmark"
                Image(systemName: symbolName)
                    .accessibilityLabel(Text("Save", bundle: .module))
            }
        }
    }
}

struct EditToolBarViewModifierConfirmTileButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let isTileEditor: Bool
    @Binding var exitReady: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(ScenesManager.self) private var scenesManager

    @ViewBuilder
    var body: some View {
        if !editorModel.hideCloseButton {
            Button {
                exitReady = true
                // Commit changes (tile coordinates are on the working copy's displayConfig)
                mapEditController.commitChanges(editorModel: editorModel)
#if os(macOS) || os(visionOS)
                scenesManager.dismissWindow(isTileEditor ? .mapTileEditor : .mapEditor)
#else
                dismiss()
#endif
            } label: {
                let symbolName = "checkmark"
                Image(systemName: symbolName)
                    .accessibilityLabel(Text("Confirm", bundle: .module))
            }
        }
    }
}

struct EditToolBarViewModifierCancelButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let isTileEditor: Bool
    @Binding var exitReady: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(ScenesManager.self) private var scenesManager

    @ViewBuilder
    var body: some View {
        if !editorModel.hideCloseButton {
            Button(role: .destructive) {
                exitReady = true
                mapEditController.discardChanges(editorModel: editorModel)
#if os(macOS) || os(visionOS)
                scenesManager.dismissWindow(isTileEditor ? .mapTileEditor : .mapEditor)
#else
                dismiss()
#endif
            } label: {
                let symbolName = "xmark"
                Image(systemName: symbolName)
                    .accessibilityLabel(Text("Cancel", bundle: .module))
            }
        }
    }
}

/// The editor's "Choose Map Pins" menu: character pins (a monster, NPC, ...) or photo pins,
/// which are linked to no character.
struct EditToolBarViewModifierShowPinSelectionButtonView: View {
    @Binding var showPinSelection: Bool
    @Binding var showPhotoPinSelection: Bool

    @Environment(ScenesManager.self) private var scenesManager
    @Environment(MapRootModel.self) private var root

    /// macOS picks photos in the photo module's own window, which writes into this model.
    let photoSelection: ItemSelectionModel

    var body: some View {
        Menu {
            Button(
                String(localized: "Character Pins", bundle: .module),
                systemImage: NetworkModules.value.icon
            ) {
#if os(macOS)
                scenesManager.openWindow(SceneId(rawValue: NetworkModules.value.linkWindowId))
#else
                showPinSelection.toggle()
#endif
                MasterRPGTips.recordMapToolUsed()
            }
            Button(
                String(localized: "Photo Pins", bundle: .module),
                systemImage: NetworkModules.photo.icon
            ) {
#if os(macOS)
                root.photoRoot.itemSelectionModel = photoSelection
                scenesManager.openWindow(SceneId(rawValue: NetworkModules.photo.linkWindowId))
#else
                showPhotoPinSelection.toggle()
#endif
                MasterRPGTips.recordMapToolUsed()
            }
        } label: {
            let isPresented = showPinSelection || showPhotoPinSelection
            let symbolName = "mappin\(isPresented ? ".and.ellipse" : "")"
            Image(systemName: symbolName)
                .contentTransition(.symbolEffect(.replace.wholeSymbol))
                .accessibilityLabel(Text("Choose Map Pins", bundle: .module))
        }
        .popoverTip(MasterRPGTips.useMapTools)
    }
}

struct EditToolBarViewModifierToggleDisplayModeButtonView: View {
    let editorModel: MapEditorSession
    let displayModeAccessibilityValue: Text

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) { editorModel.toggleDisplayMode() }
            MasterRPGTips.recordMapToolUsed()
            MasterRPGTips.recordMapDisplayModeSwitched()
        } label: {
            Image(systemName: editorModel.iconDisplayMode)
                .contentTransition(.symbolEffect(.replace.byLayer))
                .accessibilityLabel(Text("Display Mode", bundle: .module))
                .accessibilityValue(displayModeAccessibilityValue)
        }
        .popoverTip(MasterRPGTips.mapDisplayModes)
    }
}

/// Switches the editor between the 2D canvas and a 3D preview of the map on the game table.
/// Only there when the app provides a 3D preview (`MapRootModel.tablePreviewBuilder`).
struct EditToolBarViewModifierToggleTablePreviewButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    @Environment(MapRootModel.self) private var root
#if os(visionOS)
    @Environment(ScenesManager.self) private var scenesManager

    var body: some View {
        // The preview is a window of its own here, so the editor stays editable next to it.
        let isOpen = scenesManager.getSceneState(for: .mapTablePreview).isPresentedInGameMenu
        Button {
            mapEditController.toggleTablePreviewWindow(
                editorModel: editorModel,
                preview: root.tablePreview,
                scenesManager: scenesManager
            )
        } label: {
            Image(systemName: "view.3d")
                .symbolVariant(isOpen ? .fill : .none)
                .accessibilityLabel(
                    isOpen
                        ? Text("Close 3D Preview", bundle: .module)
                        : Text("Show 3D Preview", bundle: .module)
                )
        }
    }
#else
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        if root.tablePreviewBuilder != nil {
            Button {
                withAnimation(reduceMotion ? nil : .default) {
                    mapEditController.toggleTablePreview(editorModel: editorModel)
                }
            } label: {
                Image(systemName: editorModel.isTablePreview ? "view.2d" : "view.3d")
                    .contentTransition(.symbolEffect(.replace.byLayer))
                    .accessibilityLabel(
                        editorModel.isTablePreview
                            ? Text("Show 2D Editor", bundle: .module)
                            : Text("Show 3D Preview", bundle: .module)
                    )
            }
        }
    }
#endif
}

#if os(iOS)
/// Switches Apple Pencil room drawing on and off: while on, the pencil draws a room outline and
/// fingers keep panning and zooming.
struct EditToolBarViewModifierPencilDrawButtonView: View {
    let editorModel: MapEditorSession

    var body: some View {
        Toggle(isOn: Binding(
            get: { editorModel.isPencilDrawing },
            set: { editorModel.setPencilDrawing($0) }
        )) {
            Label {
                Text("Draw Room with Pencil", bundle: .module)
            } icon: {
                Image(systemName: "pencil.tip.crop.circle")
                    .symbolVariant(editorModel.isPencilDrawing ? .fill : .none)
            }
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .disabled(!editorModel.canDrawWithPencil)
    }
}
#endif

/// Starts the wall detection: the map picture is analysed and the walls found are marked over
/// the map. (`startRoomDetection`, which suggests the rooms one by one, is not offered here.)
struct EditToolBarViewModifierDetectRoomsButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    var body: some View {
        Button {
            mapEditController.startWallDetection(editorModel: editorModel)
            MasterRPGTips.recordMapToolUsed()
        } label: {
            Label {
                Text("Detect Walls", bundle: .module)
            } icon: {
                Image(systemName: "wand.and.sparkles")
            }
        }
        .labelStyle(.iconOnly)
        .disabled(!editorModel.canDetectWalls)
        .help(Text("Find the walls on the map and mark them", bundle: .module))
    }
}

/// Turns the fill tool on: after the map picture is prepared, a tap into a room fills it and
/// shows its outline with pins.
struct EditToolBarViewModifierFillRoomButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    var body: some View {
        Button {
            mapEditController.startRoomFill(editorModel: editorModel)
        } label: {
            Label {
                Text("Fill Room", bundle: .module)
            } icon: {
                Image(systemName: "paintbrush.pointed")
            }
        }
        .labelStyle(.iconOnly)
        .disabled(!editorModel.canFillRooms || editorModel.fillDetection.isVisible)
        .help(Text("Tap into a room to find its outline", bundle: .module))
    }
}

/// Turns the wall picking tool on: the user taps on a wall and on a door, the walls and doors
/// like them are found, then the rooms between them.
struct EditToolBarViewModifierPickWallsButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    var body: some View {
        Button {
            mapEditController.startWallSampling(editorModel: editorModel)
        } label: {
            Label {
                Text("Pick Walls", bundle: .module)
            } icon: {
                Image(systemName: "hand.tap")
            }
        }
        .labelStyle(.iconOnly)
        .disabled(!editorModel.canSampleWalls || editorModel.sampleDetection.isVisible)
        .help(Text("Tap on a wall and a door to find the rooms", bundle: .module))
    }
}

#if DEBUG && !os(tvOS)
/// A test of the AI wall finder: the map picture goes to the Private Cloud Compute model, which
/// traces the walls. They are shown like the walls of the wall detection. Debug builds only,
/// because it sends the picture off the device.
struct EditToolBarViewModifierFindWallsWithAIButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    var body: some View {
        if MapEditController.canFindWallsWithAI {
            Button {
                mapEditController.startAIWallDetection(editorModel: editorModel)
            } label: {
                Label {
                    Text("Find Walls with AI", bundle: .module)
                } icon: {
                    Image(systemName: "sparkle.magnifyingglass")
                }
            }
            .labelStyle(.iconOnly)
            .disabled(!editorModel.canDetectWalls)
            .help(Text("Ask the AI to trace the walls of the map. The picture is sent to Private Cloud Compute.", bundle: .module))
        }
    }
}
#endif

struct EditToolBarViewModifierHideScaleButtonView: View {
    let hideCloseButton: Bool
    @Binding var hideScales: Bool

    @ViewBuilder
    var body: some View {
        if !hideCloseButton {
            Button {
                hideScales.toggle()
            } label: {
                let symbolName = (hideScales == true) ? ("square.bottomhalf.filled") : ("square.split.1x2.fill")
                Image(systemName: symbolName)
                    .contentTransition(.symbolEffect(.replace.wholeSymbol))
                    .accessibilityLabel(Text("Toggle Scale Controls", bundle: .module))
            }
        }
    }
}

struct EditToolBarViewModifierRefreshSharedMapButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let isSharedMap: Bool
    let sharedMapHasChanges: Bool

    @Environment(MapRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions

    @ViewBuilder
    var body: some View {
        if isSharedMap {
            Button {
                guard let editedMap = editorModel.workingCopy,
                      networkActions != nil else { return }
                mapEditController.commitChanges(editorModel: editorModel)
                guard root.gameController.refreshSharedMap(from: editedMap) else { return }
                let root = root
                let networkActions = networkActions
                let mapId = editedMap.id
                // The content update below carries the entry structure, so a structural edit that
                // was held back while sharing was paused is covered by it. Chained behind earlier
                // content sends so an older update cannot arrive last. See CODE_AUDIT §5.6.
                root.rootModel.mapsWithUnsharedStructure.remove(mapId)
                root.rootModel.enqueueMapContentSend {
                    let update = await root.gameController.networkMapContentUpdate(for: mapId)
                    networkActions?.game(update, .generic, nil)
                }
            } label: {
                let symbolName = "arrow.clockwise"
                Image(systemName: symbolName)
                    .accessibilityLabel(Text("Refresh Shared Map", bundle: .module))
            }
            .disabled(!sharedMapHasChanges)
            .opacity(sharedMapHasChanges ? 1 : 0)
            .allowsHitTesting(sharedMapHasChanges)
            .accessibilityHidden(!sharedMapHasChanges)
        }
    }
}

struct EditToolBarViewModifierUndoButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) {
                _ = mapEditController.undo(editorModel: editorModel)
            }
        } label: {
            let symbolName = "arrow.uturn.backward"
            Image(systemName: symbolName)
                .accessibilityLabel(Text("Undo", bundle: .module))
        }
        .disabled(!editorModel.history.canUndo || editorModel.roomDetection.isActive)
    }
}

struct EditToolBarViewModifierRedoButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) {
                _ = mapEditController.redo(editorModel: editorModel)
            }
        } label: {
            let symbolName = "arrow.uturn.forward"
            Image(systemName: symbolName)
                .accessibilityLabel(Text("Redo", bundle: .module))
        }
        .disabled(!editorModel.history.canRedo || editorModel.roomDetection.isActive)
    }
}
