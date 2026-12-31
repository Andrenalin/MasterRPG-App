// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI
import CharacterRPG
import TipKit

struct EditToolBarViewModifier: ViewModifier {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession
    let isTileEditor: Bool

    @ScaledMetric private var iconSize: CGFloat = 24
    @Environment(MapRootModel.self) private var root
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppWindowSizeModel.self) private var appSizeModel

    @State private var exitReady: Bool = false
    @State private var hideScales: Bool = true
    @State private var showPinSelection: Bool = false
    @State private var showPhotoPinSelection: Bool = false

    @State private var selectedPin: ItemSelectionModel = ItemSelectionModel(isSingleSelection: false, allowCollections: true)
    @State private var selectedPhotoPin: ItemSelectionModel = ItemSelectionModel(isSingleSelection: false, allowCollections: false)

    @Namespace private var pinSpace

    private static let autoCommitInterval: Duration = .seconds(30)
    /// How long the walls stay unchanged before the picture is searched for walls like the last.
    private static let wallSearchDelay: Duration = .milliseconds(400)

    @ViewBuilder
    func body(content: Content) -> some View {
        if editorModel.mapMode != .edit {
            content
        } else if isTileEditor {
            // Tile Editor Mode: Simplified toolbar
            content
            #if os(macOS)
                .navigationTitle(String(localized: "Edit Tile", bundle: .module))
            #endif
                .toolbar {
#if !os(macOS)
                    ToolbarItem(placement: titlePlacement) {
                        Text("Edit Tile", bundle: .module)
                            .foregroundStyle(.primary)
                    }
#endif
                    ToolbarItem(placement: bottomBarPlacement) {
                        EditToolBarViewModifierConfirmTileButtonView(
                            mapEditController: mapEditController,
                            editorModel: editorModel,
                            isTileEditor: isTileEditor,
                            exitReady: $exitReady
                        )
                    }
                    ToolbarItemGroup(placement: bottomBarPlacement) {
                        EditToolBarViewModifierUndoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                        EditToolBarViewModifierRedoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    }
                    ToolbarItem(placement: bottomBarPlacement) {
                        EditToolBarViewModifierCancelButtonView(
                            mapEditController: mapEditController,
                            editorModel: editorModel,
                            isTileEditor: isTileEditor,
                            exitReady: $exitReady
                        )
                    }
                }
#if os(macOS)
                .toolbarBackground(.windowBackground, for: .windowToolbar)
                .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
#endif
                // Like the room editor below: closing the tile editor's window kept no edit, it
                // committed only on its checkmark. See CODE_AUDIT_31 §5.49.
                .task(id: editorModel.workingCopy?.id) {
                    guard editorModel.workingCopy != nil else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: EditToolBarViewModifier.autoCommitInterval)
                        guard !Task.isCancelled else { return }
                        mapEditController.commitChanges(editorModel: editorModel)
                    }
                }
                .onDisappear() {
                    guard !exitReady else { return }
                    mapEditController.commitChanges(editorModel: editorModel)
                }
        } else {
            // Normal Edit Mode
            content
            .overlay(alignment: .bottom) {
                if !hideScales {
                    GlassEffectContainerView {
                        VStack(spacing: 8) {
                            // On a phone undo and redo are in the action bar.
                            if appSizeModel.mode == .compact, !usesActionBar {
                                HStack(spacing: 24) {
                                    Spacer()
                                    EditToolBarViewModifierUndoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                                        .frame(width: iconSize, height: iconSize)
                                    EditToolBarViewModifierRedoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                                        .frame(width: iconSize, height: iconSize)
                                    Spacer()
                                }
                                .buttonStyle(.bordered)
                            }

                            PinScaleView(model: editorModel) { isEditing in
                                guard !isEditing else { return }
                                mapEditController.updatePinScale(
                                    editorModel.pinScale,
                                    editorModel: editorModel
                                )
                            }

                            HexMapScaleView(
                                model: editorModel,
                                onToggle: {
                                    mapEditController.toggleHexMap(editorModel: editorModel)
                                    hideScales = false
                                }
                            ) { scale in
                                mapEditController.updateHexScale(scale, editorModel: editorModel)
                            } onScaleEditingChanged: { isEditing in
                                guard !isEditing else { return }
                                mapEditController.commitHexScale(editorModel: editorModel)
                            }

                            if editorModel.maxWidthRatio != 1 || editorModel.maxHeightRatio != 1 || editorModel.isMapSizeOutOfSync {
                                MaxSizeScaleView(model: editorModel) { ratio in
                                    mapEditController.updateMaxWidth(ratio, editorModel: editorModel)
                                } onMaxHeightChanged: { ratio in
                                    mapEditController.updateMaxHeight(ratio, editorModel: editorModel)
                                } onEditingChanged: { isEditing in
                                    guard !isEditing else { return }
                                    mapEditController.commitBoundaryScale(editorModel: editorModel)
                                }
                            }
                        }
                        .padding()
                        .padding(.horizontal, 20)
                        .frame(maxWidth: 520)
#if !os(visionOS)
                        .glassEffect(.regular)
#endif
                    }
                    .padding(.horizontal)
                    .padding(.bottom, bottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .bouncy, value: hideScales)
            // The Scan button's progress: what is searched, how many are found, Stop or OK.
            .overlay(alignment: .bottom) {
                if let scan = editorModel.wallSuggestions.scan {
                    MapWallScanDialogView(
                        scan: scan,
                        stop: { mapEditController.stopScan(editorModel: editorModel) },
                        done: { mapEditController.dismissScan(editorModel: editorModel) }
                    )
                    .padding(.bottom, bottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .default, value: editorModel.wallSuggestions.scan)
            // The guide for detecting the rooms of a photo map. The scan dialog has the place while a scan runs.
            .overlay(alignment: .bottom) {
                if editorModel.roomOnboarding.isActive, editorModel.wallSuggestions.scan == nil {
                    MapRoomOnboardingOverlayView(editorModel: editorModel, mapEditController: mapEditController)
                        .padding(.bottom, bottomPadding)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .default, value: editorModel.roomOnboarding.step)
            // Offered once, on the first photo map without rooms.
            .task(id: editorModel.workingCopy?.id) {
                guard editorModel.workingCopy != nil else { return }
                mapEditController.offerRoomOnboarding(editorModel: editorModel)
            }
            // Goes on when the step is done.
            .onChange(of: mapEditController.roomOnboardingProgress(editorModel: editorModel)) {
                mapEditController.updateRoomOnboarding(editorModel: editorModel)
            }
#if !os(macOS)
            .fullScreenCover(isPresented: $showPinSelection) {
                ManagedPresentationView {
                    root.viewController.characterSelection(root: root, selectionModel: selectedPin)
                        .navigationTransition(.zoom(sourceID: "pin", in: pinSpace))
                }
            }
            .fullScreenCover(isPresented: $showPhotoPinSelection) {
                ManagedPresentationView {
                    root.viewController.photoSelection(root: root, selectionModel: selectedPhotoPin)
                }
            }
#endif
            .onChange(of: showPinSelection, initial: false) { _, newValue in
                guard !newValue, !selectedPin.selection.isEmpty else { return }
                let entryId = mapEditController.editController.editorModel.sheetEditorModel.entryId
                let monsters = selectedPin.selection.map { ItemRowModel(itemId: $0.itemId, typeId: .value) }
                withAnimation(reduceMotion ? nil : .default) {
                    mapEditController.addMonsters(entryId: entryId, location: nil, monsters: monsters, number: 1, editorModel: editorModel)
                }
                selectedPin.resetSelection(itemId: nil, entryId: nil)
            }
            // Photo pins: the picker sheet closing on iOS/visionOS, every pick in the macOS
            // window. Each photo becomes a pin without a character.
#if os(macOS)
            .onChange(of: selectedPhotoPin.selection, initial: false) {
                addSelectedPhotoPins()
            }
#else
            .onChange(of: showPhotoPinSelection, initial: false) { _, isPresented in
                guard !isPresented else { return }
                addSelectedPhotoPins()
            }
#endif
            // The working copy otherwise commits only on Save or `.onDisappear` — a crash,
            // force-quit or macOS quit with the editor open discarded the whole drawing
            // session, since the app-level exit save only ever saved the un-updated stored
            // model. A periodic auto-commit while this view is on screen gives the same
            // crash resilience without needing every app-exit path to know about an open
            // map editor. See CODE_AUDIT_17 §5.17.
            .task(id: editorModel.workingCopy?.id) {
                guard editorModel.workingCopy != nil else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: EditToolBarViewModifier.autoCommitInterval)
                    guard !Task.isCancelled else { return }
                    mapEditController.commitChanges(editorModel: editorModel)
                }
            }
            // Looks for the walls like the last one when its outline stops changing, so `+` has one ready.
            .task(id: mapEditController.wallSuggestionRequest(editorModel: editorModel)) {
                try? await Task.sleep(for: EditToolBarViewModifier.wallSearchDelay)
                guard !Task.isCancelled else { return }
                mapEditController.searchWallSuggestions(editorModel: editorModel)
            }
            // After walls, doors and windows are drawn, switching to rooms suggests the rooms they enclose.
            .onChange(of: editorModel.drawingType) { _, type in
                // A scan belongs to the type it was started for.
                mapEditController.stopScan(editorModel: editorModel)
                guard type == .room else { return }
                Task { await mapEditController.suggestRooms(editorModel: editorModel) }
            }
            .onDisappear() {
                guard !exitReady else { return }
                mapEditController.commitChanges(editorModel: editorModel)
            }
        #if os(macOS)
            .navigationTitle(navTitle)
        #endif
            .toolbar {
                Group {
                    ToolbarItem(placement: .cancellationAction) {
                        // Map tiles are no entries to walk through.
                        EditToolBarViewModifierPreviousEntryButtonView(isTileEditor: isTileEditor || editorModel.drawingType == .tile) {
                            resetSelectedIndex(shouldIncrease: false)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        EditToolBarViewModifierNextEntryButtonView(
                            isTileEditor: isTileEditor || editorModel.drawingType == .tile,
                            canIncrease: canIncrease
                        ) {
                            resetSelectedIndex(shouldIncrease: true)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        // There is nothing to scan furniture from: its catalog is where the Scan button is.
                        if editorModel.drawingType == .furniture {
                            MapFurnitureCatalogButtonView(mapEditController: mapEditController, editorModel: editorModel)
                        } else {
                            EditToolBarViewModifierScanButtonView(
                                drawingType: editorModel.drawingType,
                                isEnabled: !isTileEditor && mapEditController.canScan(editorModel: editorModel)
                                    && editorModel.wallSuggestions.scan == nil,
                                isScanning: editorModel.wallSuggestions.isScanning
                            ) {
                                mapEditController.startScan(editorModel: editorModel)
                            }
                        }
                    }
                }
#if os(macOS)
                ToolbarSpacer(.fixed, placement: bottomBarPlacement)
#else
                Group {
                    ToolbarItem(placement: titlePlacement) {
                        Text(verbatim: titleName)
                            .foregroundStyle(.primary)
                    }
                    
                    ToolbarItem(placement: subtitlePlacement) {
                        Text(verbatim: subtitleName)
                            .foregroundStyle(.secondary)
                    }
                }
#endif

                ToolbarItem(placement: bottomBarPlacement) {
                    EditToolBarViewModifierCloseButtonView(
                        mapEditController: mapEditController,
                        editorModel: editorModel,
                        exitReady: $exitReady
                    )
                }

#if !os(visionOS) && !os(tvOS)
                ToolbarSpacer(.fixed, placement: bottomBarPlacement)
#endif

                Group {
                    // On a phone the scale toggle is the first button of the action bar.
                    if !usesActionBar {
                        ToolbarItem(placement: bottomBarPlacement) {
                            EditToolBarViewModifierHideScaleButtonView(hideCloseButton: editorModel.hideCloseButton, hideScales: $hideScales)
                        }
                    }

                    ToolbarItem(placement: bottomBarPlacement) {
                        EditToolBarViewModifierRefreshSharedMapButtonView(
                            mapEditController: mapEditController,
                            editorModel: editorModel,
                            isSharedMap: isSharedMap,
                            sharedMapHasChanges: sharedMapHasChanges
                        )
                    }
                }
#if !os(visionOS) && !os(tvOS)
                ToolbarSpacer(.fixed, placement: bottomBarPlacement)
#endif

                ToolbarItemGroup(placement: bottomBarPlacement) {
                    // The 3D preview is read-only: the edit tools wait in the 2D editor.
                    if appSizeModel.mode != .compact, !editorModel.isCanvasCovered {
                        EditToolBarViewModifierUndoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                        EditToolBarViewModifierRedoButtonView(mapEditController: mapEditController, editorModel: editorModel)
                    }

                    // On a phone the display mode menu, the 3D view and then the Draw menu.
                    if usesActionBar {
                        EditToolBarViewModifierDisplayModeMenuView(editorModel: editorModel)

                        EditToolBarViewModifierToggleTablePreviewButtonView(
                            mapEditController: mapEditController,
                            editorModel: editorModel
                        )
                    }

                    if editorModel.canEditRoomOutline, !editorModel.configuration.isTileEditor, !editorModel.isCanvasCovered {
                        EditToolBarViewModifierDrawingTypeMenuView(
                            mapEditController: mapEditController,
                            editorModel: editorModel
                        )
                    }

                    if !usesActionBar, editorModel.canEditRoomOutline, !editorModel.isCanvasCovered {
                        if let entry = editedEntry {
                            EditToolBarViewModifierStructureMenuView(editorModel: editorModel, entry: entry)
                        } else if !editorModel.selectedStructureIds.isEmpty {
                            EditToolBarViewModifierStructureSelectionMenuView(editorModel: editorModel)
                        }
                    }

#if os(iOS)
                    // On a phone the pencil is in the action bar, next to the scale toggle.
                    if !usesActionBar, editorModel.canDrawWithPencil, !editorModel.isCanvasCovered {
                        EditToolBarViewModifierPencilDrawButtonView(editorModel: editorModel)
                    }
#endif

                    if !usesActionBar {
                        EditToolBarViewModifierToggleTablePreviewButtonView(
                            mapEditController: mapEditController,
                            editorModel: editorModel
                        )

                        EditToolBarViewModifierToggleDisplayModeButtonView(
                            editorModel: editorModel,
                            displayModeAccessibilityValue: displayModeAccessibilityValue
                        )
                    }

                    // On a phone the pin selection is in the action bar, after redo.
                    if !usesActionBar {
                        EditToolBarViewModifierShowPinSelectionButtonView(
                            showPinSelection: $showPinSelection,
                            showPhotoPinSelection: $showPhotoPinSelection,
                            photoSelection: selectedPhotoPin
                        )
                        .matchedTransitionSource(id: "pin", in: pinSpace)
                    }
                }

#if !os(visionOS) && !os(tvOS)
                ToolbarSpacer(.flexible, placement: bottomBarPlacement)
#endif

                ToolbarItem(placement: bottomBarPlacement) {
                    EditToolBarViewModifierCancelButtonView(
                        mapEditController: mapEditController,
                        editorModel: editorModel,
                        isTileEditor: isTileEditor,
                        exitReady: $exitReady
                    )
                }
            }
#if os(iOS)
            // The action bar sits above the bottom bar; the scale panel and the dialogs above sit on it.
            .safeAreaInset(edge: .bottom) {
                if usesActionBar {
                    EditToolBarActionBarView(
                        mapEditController: mapEditController,
                        editorModel: editorModel,
                        entry: editedEntry,
                        hideScales: $hideScales,
                        showPinSelection: $showPinSelection,
                        showPhotoPinSelection: $showPhotoPinSelection,
                        photoSelection: selectedPhotoPin,
                        pinSpace: pinSpace
                    )
                }
            }
#endif
#if os(macOS)
            .toolbarBackground(.windowBackground, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
#endif
        } // end else (edit mode)
    }
}

private extension EditToolBarViewModifier {
    /// Whether the viewer and room type actions are in a bar of their own above the bottom bar: on a phone, where the
    /// toolbars have no room for them.
    var usesActionBar: Bool {
#if os(iOS)
        appSizeModel.mode == .compact
#else
        false
#endif
    }

    var bottomPadding: CGFloat {
#if os(macOS)
        32
#else
        // The action bar is a safe area inset, so what sits above it needs no room for the toolbar.
        usesActionBar ? 8 : 92
#endif
    }

    var editController: EditController { mapEditController.editController }

    var navTitle: String {
        guard editController.editorModel.sheetEditorModel.entryId != nil else { return titleName }
        return subtitleName
    }

    var titleName: String {
        editorModel.workingCopy?.name ?? String(localized: "Untitled", bundle: .module)
    }

    var subtitleName: String {
        guard let mapModel = editorModel.workingCopy else { return "" }
        return MapEditorEntryHeader.subtitle(
            in: mapModel,
            type: editorModel.drawingType,
            entryId: editController.editorModel.sheetEditorModel.entryId,
            tileCount: editorModel.tileCount
        )
    }

    /// The room, wall, door, window or cover tile being edited, `nil` for a fill, a hex cell or none. Its texture and height
    /// are read from the working copy: the editor's own copy of the entry changes only its outline.
    var editedEntry: MapEntryModel? {
        guard let mapModel = editorModel.workingCopy,
              let entryId = editController.editorModel.sheetEditorModel.entryId else { return nil }
        if entryId == mapModel.displayConfig.id {
            return .cover(of: mapModel.displayConfig)
        }
        guard let entry = mapModel.entries.first(where: { $0.id == entryId }),
              entry.isStructure || entry.isRoom else { return nil }
        return entry
    }

    /// The entries Previous and Next walk through: those of the type chosen in the Draw menu.
    func navigableEntries(of mapModel: MapModel) -> [MapEntryModel] {
        MapEditorEntryHeader.entries(in: mapModel, type: editorModel.drawingType)
    }

    var isSharedMap: Bool {
        guard let mapId = editorModel.workingCopy?.id else { return false }
        return root.gameController.gameModel.itemData[mapId] is MapModel
    }

    var sharedMapHasChanges: Bool {
        guard let editedMap = editorModel.workingCopy else { return false }
        let savedMap = root.itemController.itemOrEmpty(for: editedMap.id)
        return !editedMap.isSame(savedMap)
            || editorModel.pinScale != savedMap.pinScale
            || editorModel.hexScale != savedMap.hexMapScale
    }

    func addSelectedPhotoPins() {
        let photoIds = selectedPhotoPin.selection.map(\.itemId)
        guard !photoIds.isEmpty else { return }
        withAnimation(reduceMotion ? nil : .default) {
            mapEditController.addPhotoPins(photoIds: photoIds, editorModel: editorModel)
        }
        selectedPhotoPin.resetSelection(itemId: nil, entryId: nil)
    }

    func resetSelectedIndex(shouldIncrease: Bool) {
        guard let mapModel = editorModel.workingCopy else { return }
        if shouldIncrease && !canIncrease {
            guard let entryId = mapEditController.addEntry(editorModel: editorModel) else { return }
            withAnimation(reduceMotion ? nil : .default) {
                editController.editorModel.sheetEditorModel.entryId = entryId
            }
            return
        }

        let entries = navigableEntries(of: mapModel)
        guard editController.editorModel.sheetEditorModel.entryId != nil else {
            if let first = entries.first {
                withAnimation(reduceMotion ? nil : .default) {
                    editController.editorModel.sheetEditorModel.entryId = first.id
                }
            }
            return
        }
        guard let index = currentIndex else { return }

        let nextIndex = shouldIncrease ? index.advanced(by: 1) : index.advanced(by: -1)
        if nextIndex >= 0 && nextIndex < entries.count {
            withAnimation(reduceMotion ? nil : .default) {
                editController.editorModel.sheetEditorModel.entryId = entries[nextIndex].id
            }
        }
    }

    var canIncrease: Bool {
        guard let mapModel = editorModel.workingCopy else { return false }
        guard editController.editorModel.sheetEditorModel.entryId != nil else {
            return !navigableEntries(of: mapModel).isEmpty
        }

        guard let index = currentIndex else { return false }

        return index + 1 < navigableEntries(of: mapModel).count
    }

    var currentIndex: Int? {
        guard let mapModel = editorModel.workingCopy else { return nil }
        guard let entryId = editController.editorModel.sheetEditorModel.entryId else { return nil }
        return navigableEntries(of: mapModel).firstIndex(where: { $0.id == entryId })
    }

    var displayModeAccessibilityValue: Text {
        switch editorModel.displayMode {
        case .master:
            Text("Master", bundle: .module)
        case .player:
            Text("Player", bundle: .module)
        case .reader:
            Text("Reader", bundle: .module)
        }
    }

    var bottomBarPlacement: ToolbarItemPlacement {
#if os(macOS)
        .automatic
#else
        .bottomBar
#endif
    }

    var titlePlacement: ToolbarItemPlacement {
#if os(iOS)
        .title
#else
        .automatic
#endif
    }

    var subtitlePlacement: ToolbarItemPlacement {
#if os(iOS)
        .subtitle
#else
        .automatic
#endif
    }
}

// Extracted button subviews for this toolbar's overflow items live in
// EditMapToolBarButtons.swift — see CODE_AUDIT §9.13.

#Preview("New Modifier") {
    @Previewable var editController: EditController = .preview
    @Previewable var editorModel = MapEditorSession(
        map: .empty,
        image: AKImage(),
        photoDegrees: 0,
        containerSize: CGSize(width: 400, height: 600)
    )

    NavigationStack {
        VStack {
            Rectangle().fill(Color.green.gradient).ignoresSafeArea()
        }
        .modifier(EditToolBarViewModifier(
            mapEditController: MapEditController(editController: editController),
            editorModel: editorModel,
            isTileEditor: false
        ))
    }
}
