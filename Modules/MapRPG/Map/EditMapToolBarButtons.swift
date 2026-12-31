// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SpaceRPG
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
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            let symbolName = canIncrease ? "forward" : "plus"
            Image(systemName: symbolName)
                .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
                .accessibilityLabel(Text(canIncrease ? "Next Entry" : "Add Entry", bundle: .module))
        }
        .disabled(isTileEditor)
    }
}

/// The Scan button next to `+`: looks in the map picture for more walls, doors or windows like the last one, or for the rooms
/// the walls enclose, and shows what it finds for the user to confirm. A spinner takes the place of the symbol while it works.
struct EditToolBarViewModifierScanButtonView: View {
    let drawingType: MapRoomType
    /// Whether there is something to scan from: see `MapEditController.canScan(editorModel:)`.
    let isEnabled: Bool
    let isScanning: Bool
    let action: () -> Void

    var body: some View {
        Button {
            MasterRPGTips.recordMapScanned()
            action()
        } label: {
            if isScanning {
                ProgressView()
                    .accessibilityLabel(Text("Scan Map", bundle: .module))
            } else {
                Image(systemName: "sparkle.magnifyingglass")
                    .accessibilityLabel(Text("Scan Map", bundle: .module))
            }
        }
        .disabled(!isEnabled || isScanning)
        .help(helpText)
        .popoverTip(MasterRPGTips.scanMap)
        // The tip is worth showing once the button is on: before that there is nothing to scan from.
        .onChange(of: isEnabled, initial: true) { _, enabled in
            MasterRPGTips.setMapScanAvailable(enabled)
        }
        .onDisappear {
            MasterRPGTips.setMapScanAvailable(false)
        }
    }

    /// What the button does, and when it is off, what it waits for.
    private var helpText: Text {
        switch (isEnabled, drawingType) {
        case (true, _): Text("Scan Map", bundle: .module)
        case (false, .room): Text("Rooms are scanned for when the map has more than three walls.", bundle: .module)
        case (false, .door): Text("Draw two walls and a door first, then scan the map picture for more like it.", bundle: .module)
        case (false, .window): Text("Draw two walls and a window first, then scan the map picture for more like it.", bundle: .module)
        case (false, _): Text("Draw a wall first, then scan the map picture for more like it.", bundle: .module)
        }
    }
}

struct EditToolBarViewModifierPreviousEntryButtonView: View {
    let isTileEditor: Bool
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            let symbolName = "backward"
            Image(systemName: symbolName)
                .accessibilityLabel(Text("Previous Entry", bundle: .module))
        }
        .disabled(isTileEditor)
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

/// Chooses the display mode from a menu like the Draw menu: the phone's bottom bar has no room for the three modes, and a
/// button that cycles through them hides which one comes next.
struct EditToolBarViewModifierDisplayModeMenuView: View {
    let editorModel: MapEditorSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            Picker(selection: Binding(
                get: { editorModel.displayMode },
                set: { mode in
                    withAnimation(reduceMotion ? nil : .default) { editorModel.setDisplayMode(mode) }
                    MasterRPGTips.recordMapToolUsed()
                    MasterRPGTips.recordMapDisplayModeSwitched()
                }
            )) {
                ForEach(MapDisplayMode.allCases) { mode in
                    Label {
                        mode.titleText
                    } icon: {
                        Image(systemName: MapEditorSession.icon(for: mode))
                    }
                    .tag(mode)
                }
            } label: {
                Text("Display Mode", bundle: .module)
            }
        } label: {
            Label {
                Text("Display Mode", bundle: .module)
            } icon: {
                Image(systemName: editorModel.iconDisplayMode)
            }
        }
        .accessibilityValue(editorModel.displayMode.titleText)
        .popoverTip(MasterRPGTips.mapDisplayModes)
    }
}

private extension MapDisplayMode {
    var titleText: Text {
        switch self {
        case .master:
            Text("Master", bundle: .module)
        case .player:
            Text("Player", bundle: .module)
        case .reader:
            Text("Reader", bundle: .module)
        }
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
    /// Marks the armed pencil by the filled symbol instead of the filled box of a toggle button, for a bar of plain icon buttons.
    var highlightsWithTint: Bool = false

    var body: some View {
        if highlightsWithTint {
            Button {
                editorModel.setPencilDrawing(!editorModel.isPencilDrawing)
            } label: {
                Label {
                    Text("Draw Room with Pencil", bundle: .module)
                } icon: {
                    Image(systemName: "pencil.tip.crop.circle")
                        .symbolVariant(editorModel.isPencilDrawing ? .fill : .none)
                }
            }
            .accessibilityAddTraits(editorModel.isPencilDrawing ? .isSelected : [])
            .disabled(!editorModel.canDrawWithPencil)
        } else {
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
}
#endif

/// Switches what the editor edits: rooms (the default), walls, doors or windows. The header and Previous and Next follow.
struct EditToolBarViewModifierDrawingTypeMenuView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    var body: some View {
        Menu {
            Picker(selection: Binding(
                get: { editorModel.drawingType },
                set: { mapEditController.changeDrawingType($0, editorModel: editorModel) }
            )) {
                ForEach(MapEditorSession.drawingTypes, id: \.self) { type in
                    Label {
                        Text(type.title, bundle: .module)
                    } icon: {
                        Image(systemName: type.symbolName)
                    }
                    .tag(type)
                }
            } label: {
                Text("Draw", bundle: .module)
            }
        } label: {
            Label {
                Text("Draw", bundle: .module)
            } icon: {
                Image(systemName: editorModel.drawingType.symbolName)
            }
        }
        .accessibilityValue(Text(editorModel.drawingType.title, bundle: .module))
    }
}

/// The actions of the entry being edited: of a wall, door or window its texture on the 3D table, its height and deleting it; of
/// a room its floor texture, picking its walls or doors together, and deleting it; of the cover tile deleting it. Only there
/// while one is being edited.
struct EditToolBarViewModifierStructureMenuView: View {
    let editorModel: MapEditorSession
    let entry: MapEntryModel

    var body: some View {
        Menu {
            if entry.isCover {
                Button(String(localized: "Delete Cover Tile", bundle: .module), systemImage: "trash", role: .destructive) {
                    editorModel.route(.deleteCover)
                }
            } else if entry.isRoom {
                EditToolBarViewModifierTextureMenuView(editorModel: editorModel, entryIds: [entry.id], isRoom: true, textureId: entry.textureId)
                Button(String(localized: "Select All Walls", bundle: .module), systemImage: MapRoomType.wall.symbolName) {
                    editorModel.route(.selectStructures(type: .wall, roomId: entry.id))
                }
                Button(String(localized: "Select All Doors", bundle: .module), systemImage: MapRoomType.door.symbolName) {
                    editorModel.route(.selectStructures(type: .door, roomId: entry.id))
                }
                Button(String(localized: "Generate Room…", bundle: .module), systemImage: "wand.and.stars") {
                    editorModel.route(.beginGeneratingRoom(entry.id))
                }
                Button(String(localized: "Delete Room", bundle: .module), systemImage: "trash", role: .destructive) {
                    editorModel.route(.deleteRoom(entry.id))
                }
            } else {
                EditToolBarViewModifierTextureMenuView(editorModel: editorModel, entryIds: [entry.id], isRoom: false, textureId: entry.textureId)
                if entry.isLightSource {
                    Button(
                        entry.isBurning ? String(localized: "Put Out", bundle: .module) : String(localized: "Light", bundle: .module),
                        systemImage: entry.isBurning ? "flame" : "flame.fill"
                    ) {
                        editorModel.route(.toggleLight(entry.id))
                    }
                }
                if entry.isFurniture {
                    Button(String(localized: "Rotate Right", bundle: .module), systemImage: "rotate.right") {
                        editorModel.route(.rotateFurniture(entryId: entry.id, radians: .pi / 4))
                    }
                    Button(String(localized: "Rotate Left", bundle: .module), systemImage: "rotate.left") {
                        editorModel.route(.rotateFurniture(entryId: entry.id, radians: -.pi / 4))
                    }
                    Button(String(localized: "Larger", bundle: .module), systemImage: "plus.magnifyingglass") {
                        editorModel.route(.scaleFurniture(entryId: entry.id, factor: MapEditController.furnitureSizeStep))
                    }
                    Button(String(localized: "Smaller", bundle: .module), systemImage: "minus.magnifyingglass") {
                        editorModel.route(.scaleFurniture(entryId: entry.id, factor: 1 / MapEditController.furnitureSizeStep))
                    }
                    Button(String(localized: "Duplicate", bundle: .module), systemImage: "plus.square.on.square") {
                        editorModel.route(.duplicateFurniture(entry.id))
                    }
                }
                Button(String(localized: "Higher", bundle: .module), systemImage: "arrow.up.to.line") {
                    editorModel.route(.stepStructureHeight(entryId: entry.id, higher: true))
                }
                Button(String(localized: "Lower", bundle: .module), systemImage: "arrow.down.to.line") {
                    editorModel.route(.stepStructureHeight(entryId: entry.id, higher: false))
                }
                Button(String(localized: "Delete", bundle: .module), systemImage: "trash", role: .destructive) {
                    editorModel.route(.deleteStructure(entry.id))
                }
            }
        } label: {
            Label {
                if let kind = entry.furnitureKind {
                    Text(kind.title)
                } else {
                    Text(MapEditorEntryHeader.typeName(entry.roomType))
                }
            } icon: {
                Image(systemName: entry.furnitureKind?.symbolName ?? entry.roomType.symbolName)
            }
        }
    }
}

/// The actions of the walls or doors that are picked together (those along a room): their texture, their height and deleting
/// them act on all of them at once.
struct EditToolBarViewModifierStructureSelectionMenuView: View {
    let editorModel: MapEditorSession

    var body: some View {
        let ids = editorModel.selectedStructureIds
        let entries = editorModel.workingCopy?.entries.filter { ids.contains($0.id) } ?? []
        // The check mark of the texture menu shows only when all of them wear the same one.
        let textures = Set(entries.map(\.textureId))
        Menu {
            EditToolBarViewModifierTextureMenuView(
                editorModel: editorModel, entryIds: ids, isRoom: false,
                textureId: textures.count == 1 ? textures.first ?? nil : nil,
                hasTexture: entries.contains { $0.textureId != nil }
            )
            Button(String(localized: "Higher", bundle: .module), systemImage: "arrow.up.to.line") {
                editorModel.route(.stepStructuresHeight(entryIds: ids, higher: true))
            }
            Button(String(localized: "Lower", bundle: .module), systemImage: "arrow.down.to.line") {
                editorModel.route(.stepStructuresHeight(entryIds: ids, higher: false))
            }
            Button(String(localized: "Delete", bundle: .module), systemImage: "trash", role: .destructive) {
                editorModel.route(.deleteStructures(ids))
            }
        } label: {
            Label {
                Text("\(ids.count) Selected", bundle: .module)
            } icon: {
                Image(systemName: (entries.first?.roomType ?? editorModel.drawingType).symbolName)
            }
        }
    }
}

/// The texture actions of a room (its floor) or of walls, doors or windows (their faces): choosing one of the textures of the
/// app or a Photo, and removing it. Acts on every entry of `entryIds`.
private struct EditToolBarViewModifierTextureMenuView: View {
    let editorModel: MapEditorSession
    let entryIds: [UUID]
    let isRoom: Bool
    /// The texture all of them wear, for the check mark.
    let textureId: UUID?
    /// Whether the remove action is offered; by default when `textureId` is set.
    var hasTexture: Bool?

    var body: some View {
        Menu {
            // The textures of the app first, then a Photo of the library.
            ForEach(MapGeneratorFloorTexture.Category.allCases) { category in
                Section {
                    ForEach(category.textures) { texture in
                        // A new texture keeps the size the entry has.
                        let id = MapSystemTexture.id(of: texture, size: isRoom ? .standard : currentSize)
                        Button {
                            editorModel.route(event(photoId: id))
                        } label: {
                            Label {
                                Text(texture.title)
                            } icon: {
                                Image(systemName: currentTexture == texture ? "checkmark" : "square.grid.3x3")
                            }
                        }
                    }
                } header: {
                    Text(category.title)
                }
            }
            Divider()
            Button(String(localized: "Photo…", bundle: .module), systemImage: "photo") {
                editorModel.beginTextureSelection(forAll: entryIds)
            }
        } label: {
            Label {
                if isRoom {
                    Text("Choose Floor Texture", bundle: .module)
                } else {
                    Text("Choose Texture", bundle: .module)
                }
            } icon: {
                Image(systemName: "photo")
            }
        }
        // How large the pattern of a texture of the app is on the faces: fine to huge.
        if !isRoom, let currentTexture {
            Menu {
                ForEach(MapSystemTextureSize.allCases) { size in
                    Button {
                        editorModel.route(event(photoId: MapSystemTexture.id(of: currentTexture, size: size)))
                    } label: {
                        Label {
                            Text(size.title)
                        } icon: {
                            Image(systemName: currentSize == size ? "checkmark" : "ruler")
                        }
                    }
                }
            } label: {
                Label(String(localized: "Texture Size", bundle: .module), systemImage: "arrow.up.left.and.arrow.down.right")
            }
        }
        if hasTexture ?? (textureId != nil) {
            Button(
                isRoom ? String(localized: "Remove Floor Texture", bundle: .module) : String(localized: "Remove Texture", bundle: .module),
                systemImage: "photo.badge.minus"
            ) {
                editorModel.route(event(photoId: nil))
            }
        }
    }

    /// The texture of the app all of them wear, whatever its size; `nil` for a Photo, none, or different ones.
    private var currentTexture: MapGeneratorFloorTexture? { textureId.flatMap(MapSystemTexture.texture(for:)) }

    private var currentSize: MapSystemTextureSize { textureId.flatMap(MapSystemTexture.size(for:)) ?? .standard }

    private func event(photoId: UUID?) -> MapEditorEvent {
        if isRoom, let roomId = entryIds.first { return .setFloorTexture(entryId: roomId, photoId: photoId) }
        if entryIds.count == 1, let entryId = entryIds.first { return .setStructureTexture(entryId: entryId, photoId: photoId) }
        return .setStructuresTexture(entryIds: entryIds, photoId: photoId)
    }
}

extension MapRoomType {
    /// The name of a type the editor draws, as a key of the module's strings.
    var title: LocalizedStringKey {
        switch self {
        case .room, .hexGrid: "Room"
        case .wall: "Wall"
        case .door: "Door"
        case .window: "Window"
        case .fill: "Fill"
        case .furniture: "Furniture"
        case .cover: "Cover Tile"
        case .tile: "Map Tile"
        }
    }

    /// The colour the editor draws the type in: rooms green, walls yellow, doors red, windows blue, fills violet.
    var editorColor: Color {
        switch self {
        case .room, .hexGrid: .green
        case .wall: .yellow
        case .door: .red
        case .window: .blue
        case .fill: .purple
        case .furniture: .brown
        case .cover: .orange
        case .tile: .accentColor
        }
    }

    /// Whether the editor draws `drawn`: a hex cell is a room. Without a type being drawn every type is highlighted.
    func isHighlighted(by drawn: MapRoomType?) -> Bool {
        guard let drawn else { return true }
        return (self == .hexGrid ? .room : self) == (drawn == .hexGrid ? .room : drawn)
    }

    /// The colour of the type in the editor while it draws `drawn`: its own colour for that type, grey for all the others.
    func editorColor(highlighting drawn: MapRoomType?) -> Color {
        isHighlighted(by: drawn) ? editorColor : Color.gray
    }

    var symbolName: String {
        switch self {
        case .room, .hexGrid: "pentagon"
        case .fill: "square.dashed.inset.filled"
        case .wall: "rectangle.split.3x1"
        case .door: "door.left.hand.open"
        case .window: "window.vertical.closed"
        case .furniture: "chair"
        case .cover: "rectangle.dashed"
        case .tile: "map"
        }
    }
}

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
                guard root.gameController.isInGame(mapId: editedMap.id) else { return }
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
        .disabled(!editorModel.history.canUndo)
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
        .disabled(!editorModel.history.canRedo)
    }
}
