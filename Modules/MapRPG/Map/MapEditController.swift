// @copyright André Trettin

import CoreRPG
import SwiftUI

// Split out of this file — see CODE_AUDIT §9.13:
// - MapEditController+Tile.swift: tile editor
// - MapEditController+Sync.swift: external (CloudKit/other window) merge
// - MapEditController+Pins.swift: pin mutations, drop pin, add monsters
// - MapEditController+Rooms.swift: room mutations, entry/map navigation, coordinate/tap handling
// - MapEditController+HexGrid.swift: hex map
// - MapEditController+Boundary.swift: entry boundary rescaling
//
// `synchronizeWorkingCopy`/`syncDisplayEntries` below are internal rather
// than `private` so those files can reach them — Swift's `private` only
// extends to same-file extensions.

struct MapEditController {
    let editController: EditController
}

// MARK: - Working Copy Lifecycle

extension MapEditController {
    @MainActor
    func prepareWorkingCopy(from map: MapModel, editorModel: MapEditorSession) {
        guard editorModel.workingCopy?.id != map.id else { return }
        editorModel.workingCopy = map.copy()
        editorModel.externalBaseline = map.copy()
        editorModel.mapAtOpen = map.copy()
        // An entry selected on the map the editor was switched from is none of this one's: it would be edited as an empty
        // room that is never saved. See CODE_AUDIT_32 §5.22.
        if let selected = editController.editorModel.sheetEditorModel.entryId, selected != map.displayConfig.id,
           !map.entries.contains(where: { $0.id == selected }) {
            editController.editorModel.sheetEditorModel.entryId = nil
        }
        if let copy = editorModel.workingCopy {
            editorModel.pinScale = copy.pinScale
            editorModel.hexScale = copy.hexMapScale
            editorModel.isHexMap = copy.entries.contains(where: { $0.isHexGrid })
            // Placed like `resetPlayerAndPins`. See CODE_AUDIT_31 §5.21.
            editorModel.pins.mapPins = MapPinPlacement.displayPins(copy.mapPins, in: copy, pinScale: copy.pinScale)
            editorModel.maxWidthRatio = editController.maxWidthRatio(for: copy)
            editorModel.maxHeightRatio = editController.maxHeightRatio(for: copy)
            editorModel.isMapSizeOutOfSync = editController.isMapSizeOutOfSync(for: copy)
            editorModel.history.reset(
                to: MapEditorSnapshot(
                    map: copy,
                    activeEntryId: editController.editorModel.sheetEditorModel.entryId
                )
            )
        }
    }

    @MainActor
    func commitChanges(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy,
              // A map deleted for good while its editor was open stays deleted.
              let stored = editController.itemController.itemSync(for: copy.id) else { return }
        // What was changed elsewhere first: the editor's fields are written whole.
        mergeExternalChanges(editorModel: editorModel)
        synchronizeWorkingCopy(editorModel: editorModel)

        // The editor owns rooms, tile coordinates, pins, and map presentation
        // scales. Merge only those fields into the latest stored model so a
        // working copy opened before a photo/cache update cannot clear the
        // map's photo metadata when the editor is dismissed.
        let updated = stored.copy()
        Self.applyEditorFields(of: copy, to: updated)
        editorModel.externalBaseline = updated.copy()
        // Map content stays in game memory while a game runs (user decision; CODE_AUDIT_Edit_Save §5.13).
        editController.save(
            updated: updated,
            message: String(localized: "map updated", bundle: .module),
            forceSave: false
        )
    }

    /// Writes the editor-owned fields of the map as it was opened back, undoing the editor's
    /// auto-commits. It used to undo as many steps of the shared item undo stack as were added
    /// while the editor was open: that also undid edits of the same map made in the main window,
    /// and once the stack dropped old steps some editor changes stayed. See CODE_AUDIT_31 §5.22.
    @MainActor
    func discardChanges(editorModel: MapEditorSession) {
        // Cancel keeps what was changed elsewhere. See CODE_AUDIT_32 §5.4.
        mergeExternalChanges(editorModel: editorModel)
        guard let original = editorModel.mapAtOpen,
              let current = editController.itemController.itemSync(for: original.id)?.copy(),
              !Self.hasSameEditorFields(original, current)
        else { return }
        Self.applyEditorFields(of: original, to: current)
        editController.save(
            updated: current,
            message: String(localized: "map updated", bundle: .module),
            forceSave: false
        )
    }

    /// Writes the room being edited into the working copy. The editor owns its outline and
    /// visibility; its name and text come from the working copy, which takes external changes.
    /// The whole stale editor copy used to be written, so a description typed in the entry
    /// editor while the room was selected here was lost on the next commit. See CODE_AUDIT_31 §5.23.
    @MainActor
    static func flush(_ entry: MapEntryModel, into copy: MapModel) {
        // The cover tile is no entry of the map: its points are the map's tile coordinates.
        if entry.isCover {
            writeCover(entry, into: copy)
            return
        }
        guard copy.entries.contains(where: { $0.id == entry.id }) else { return }
        var merged = copy[entry.id]
        if merged.coordinates != entry.coordinates { merged.coordinates = entry.coordinates }
        merged.isHexGrid = entry.isHexGrid
        merged.isShown = entry.isShown
        merged.focused = entry.focused
        merged.displayState = entry.displayState
        copy[entry.id] = merged
    }

    /// The fields the editor owns: rooms, tile coordinates, pins and the presentation scales.
    /// Other fields (the photo and its metadata) come from the stored model.
    @MainActor
    static func applyEditorFields(of source: MapModel, to target: MapModel) {
        target.entries = source.entries
        target.displayConfig = source.displayConfig
        target.pinScale = source.pinScale
        target.hexMapScale = source.hexMapScale
        target.pixelsPerMeter = source.pixelsPerMeter
        target.mapPins = source.mapPins
    }

    @MainActor
    private static func hasSameEditorFields(_ lhs: MapModel, _ rhs: MapModel) -> Bool {
        lhs.entries == rhs.entries
            && lhs.displayConfig == rhs.displayConfig
            && lhs.pinScale == rhs.pinScale
            && lhs.hexMapScale == rhs.hexMapScale
            && lhs.pixelsPerMeter == rhs.pixelsPerMeter
            && lhs.mapPins == rhs.mapPins
    }
}

// MARK: - Editor History

extension MapEditController {
    @MainActor
    @discardableResult
    func recordMutation(
        _ title: String,
        editorModel: MapEditorSession
    ) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        // The 3D table draws the working copy again, whether or not the history kept a step.
        editorModel.tableLink.noteChange()
        return editorModel.history.record(
            MapEditorSnapshot(
                map: copy,
                activeEntryId: editController.editorModel.sheetEditorModel.entryId
            ),
            title: title
        )
    }

    @MainActor
    @discardableResult
    func undo(editorModel: MapEditorSession) -> Bool {
        guard let snapshot = editorModel.history.undo() else { return false }
        restore(snapshot, editorModel: editorModel)
        return true
    }

    @MainActor
    @discardableResult
    func redo(editorModel: MapEditorSession) -> Bool {
        guard let snapshot = editorModel.history.redo() else { return false }
        restore(snapshot, editorModel: editorModel)
        return true
    }

    @MainActor
    func synchronizeWorkingCopy(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy else { return }
        if editorModel.configuration.isTileEditor {
            if let tileEntry = editorModel.editEntries.entries.first {
                copy.displayConfig.tileCoordinates = tileEntry.coordinates
            }
        } else {
            for entry in editorModel.editEntries.entries {
                Self.flush(entry, into: copy)
            }
        }
        // The session shows unplaced pins at their display location; they stay unplaced.
        // See CODE_AUDIT_31 §5.21.
        copy.mapPins = MapPinPlacement.storedPins(editorModel.pins.mapPins, stored: copy.mapPins, in: copy, pinScale: copy.pinScale)
        copy.pinScale = editorModel.pinScale
        copy.hexMapScale = editorModel.hexScale
    }

    @MainActor
    private func restore(
        _ snapshot: MapEditorSnapshot,
        editorModel: MapEditorSession
    ) {
        // `undo()`/`redo()` hand out a new snapshot whose init already copied the map; a second
        // copy here duplicated the whole map again. See CODE_AUDIT_31 §7.4.
        let copy = snapshot.map
        editorModel.workingCopy = copy
        editorModel.pinScale = copy.pinScale
        editorModel.hexScale = copy.hexMapScale
        editorModel.isHexMap = copy.entries.contains(where: { $0.isHexGrid })
        editorModel.maxWidthRatio = editController.maxWidthRatio(for: copy)
        editorModel.maxHeightRatio = editController.maxHeightRatio(for: copy)
        editorModel.isMapSizeOutOfSync = editController.isMapSizeOutOfSync(for: copy)
        editorModel.pins.mapPins = MapPinPlacement.displayPins(copy.mapPins, in: copy, pinScale: copy.pinScale)
        editorModel.clearSelections()
        // Undo and redo replace the working copy: the 3D table reads the new one.
        editorModel.tableLink.noteChange()

        if editorModel.configuration.isTileEditor {
            let tileEntry = MapEntryModel(
                id: copy.displayConfig.id,
                name: String(localized: "Tile", bundle: .module),
                content: "",
                coordinates: copy.displayConfig.tileCoordinates,
                isShown: true
            )
            editorModel.editEntries.resetEntries(mapId: copy.id, entries: [tileEntry])
            editorModel.entries.resetEntries(mapId: copy.id, entries: [])
            return
        }

        let activeEntryId = snapshot.activeEntryId.flatMap { entryId in
            entryId == copy.displayConfig.id
                || copy.entries.contains(where: { $0.id == entryId && ($0.isRoom || $0.isStructure || $0.isFill) })
                ? entryId
                : nil
        }
        // The header and Previous and Next follow the type of the entry being edited.
        if let activeEntryId {
            editorModel.setDrawingType(Self.entry(withId: activeEntryId, in: copy).roomType)
        }
        let activeEntries = activeEntryId.map { [Self.entry(withId: $0, in: copy)] } ?? []
        editorModel.editEntries.resetEntries(mapId: copy.id, entries: activeEntries)
        syncDisplayEntries(from: copy, editorModel: editorModel)
        editorModel.focusId = copy.entries.first(where: \.focused)?.id
        editController.editorModel.sheetEditorModel.entryId = activeEntryId
    }
}
