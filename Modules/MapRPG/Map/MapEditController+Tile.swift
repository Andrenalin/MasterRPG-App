// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// Split out of MapEditController.swift — see CODE_AUDIT §9.13.

extension MapEditController {
    @MainActor
    func prepareTileWorkingCopy(from map: MapModel, editorModel: MapEditorSession) {
        prepareWorkingCopy(from: map, editorModel: editorModel)
        let displayConfig = editorModel.workingCopy?.displayConfig ?? map.displayConfig

        let tileEntry = MapEntryModel(
            id: displayConfig.id,
            name: String(localized: "Tile", bundle: .module),
            content: "",
            coordinates: displayConfig.tileCoordinates,
            isShown: true
        )
        editorModel.editEntries.resetEntries(mapId: map.id, entries: [tileEntry])
    }

    /// Writes the points of the cover tile's stand-in into the map's tile coordinates.
    @MainActor
    static func writeCover(_ entry: MapEntryModel, into copy: MapModel) {
        if copy.displayConfig.tileCoordinates != entry.coordinates {
            copy.displayConfig.tileCoordinates = entry.coordinates
        }
    }

    /// Writes an edited entry into the working copy: a room, wall, door, window or fill into its entries, the cover tile into
    /// the display configuration.
    @MainActor
    static func write(_ entry: MapEntryModel, into copy: MapModel) {
        if entry.isCover {
            writeCover(entry, into: copy)
        } else {
            copy[entry.id] = entry
        }
    }

    /// The entry with the id in the working copy, the cover tile's stand-in for the id of the display configuration.
    @MainActor
    static func entry(withId entryId: UUID, in copy: MapModel) -> MapEntryModel {
        entryId == copy.displayConfig.id ? .cover(of: copy.displayConfig) : copy[entryId]
    }

    /// Starts the cover tile with the points, as the entry being edited. A map has one cover tile: there is none to start
    /// while it has points.
    @MainActor
    func addCover(coordinates: [CGPoint], editorModel: MapEditorSession) -> UUID? {
        guard let copy = editorModel.workingCopy, copy.displayConfig.tileCoordinates.isEmpty else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.displayConfig.tileCoordinates = coordinates
        let entry = MapEntryModel.cover(of: copy.displayConfig)
        editController.editorModel.sheetEditorModel.entryId = entry.id
        editorModel.editEntries.resetEntries(mapId: copy.id, entries: [entry])
        recordMutation(String(localized: "Add cover tile", bundle: .module), editorModel: editorModel)
        return entry.id
    }

    /// A tap inside the cover tile while the editor draws that type and no entry is being edited makes the tile the one
    /// being edited.
    /// - Returns: whether the tile was hit.
    @MainActor
    @discardableResult
    func selectCover(atViewport location: CGPoint, editorModel: MapEditorSession) -> Bool {
        guard editorModel.mapMode == .edit, editorModel.displayMode != .player,
              !editorModel.configuration.isTileEditor, editorModel.drawingType == .cover,
              editorModel.editEntries.entries.isEmpty,
              let copy = editorModel.workingCopy else { return false }
        let cover = MapEntryModel.cover(of: copy.displayConfig)
        guard cover.contains(editorModel.contentPoint(fromViewport: location)) else { return false }
        beginEditingEntry(cover.id, editorModel: editorModel)
        return true
    }

    /// Removes the cover tile: the fog of hidden rooms is the solid colour again. One undo step.
    /// - Returns: whether there was a cover tile to remove.
    @MainActor
    @discardableResult
    func deleteCover(editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        if editorModel.editEntries.entries.first?.isCover == true {
            editorModel.editEntries.resetEntries(mapId: copy.id, entries: [])
            editController.editorModel.sheetEditorModel.entryId = nil
        }
        guard !copy.displayConfig.tileCoordinates.isEmpty else { return false }
        copy.displayConfig.tileCoordinates = []
        return recordMutation(String(localized: "Delete cover tile", bundle: .module), editorModel: editorModel)
    }

    @MainActor
    func addTileCoordinate(_ coordinate: CGPoint, editorModel: MapEditorSession) {
        guard var tileEntry = editorModel.editEntries.entries.first else { return }
        tileEntry.coordinates.append(coordinate)
        editorModel.editEntries.setEntry(entry: tileEntry)
        syncTileCoordinates(
            tileEntry.coordinates,
            editorModel: editorModel,
            recordsHistory: true
        )
    }

    @MainActor
    func addTileCoordinateFromCanvas(_ coordinate: CGPoint, editorModel: MapEditorSession) {
        addTileCoordinate(coordinate, editorModel: editorModel)
    }

    @MainActor
    func syncTileCoordinates(
        _ coordinates: [CGPoint],
        editorModel: MapEditorSession,
        recordsHistory: Bool = false
    ) {
        editorModel.workingCopy?.displayConfig.tileCoordinates = coordinates
        if recordsHistory {
            recordMutation(
                String(localized: "Edit tile", bundle: .module),
                editorModel: editorModel
            )
        }
    }
}
