// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// The walls, doors and windows of a map. Each one is a polygon like a room: the editor picks one with Previous and Next
// (or a tap), places its points with needles, and gives it a texture and a height.

extension MapEditController {
    /// How close to a wall, door or window a tap counts as on it, in points on the screen. They are thin.
    static let structureTapSlop: CGFloat = 14

    /// Switches what the editor edits. The entry being edited is of the old type, so it is put down first; the header and
    /// Previous and Next then walk through the entries of the new type.
    @MainActor
    func changeDrawingType(_ type: MapRoomType, editorModel: MapEditorSession) {
        guard type != editorModel.drawingType, MapEditorSession.drawingTypes.contains(type) else { return }
        endEditingEntry(editorModel: editorModel)
        editorModel.setDrawingType(type)
    }

    /// Makes the entry the one being edited: it gets its needles, and in the room list's place the header names it.
    @MainActor
    func beginEditingEntry(_ entryId: UUID, editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy,
              entryId == copy.displayConfig.id || copy.entries.contains(where: { $0.id == entryId }) else { return }
        editController.editorModel.sheetEditorModel.entryId = entryId
        changeMap(map: copy, currentEntryId: entryId, editorModel: editorModel)
    }

    /// Puts the entry being edited down, with its outline kept in the working copy.
    @MainActor
    func endEditingEntry(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy else { return }
        editController.editorModel.sheetEditorModel.entryId = nil
        changeMap(map: copy, currentEntryId: nil, editorModel: editorModel)
    }

    /// A tap on a wall, door or window while no entry is being edited makes it the one being edited, and switches the
    /// editor to its type.
    /// - Returns: whether a structure was hit; `false` while an entry is being edited, so its points keep the tap.
    @MainActor
    @discardableResult
    func selectStructure(atViewport location: CGPoint, editorModel: MapEditorSession) -> Bool {
        guard editorModel.mapMode == .edit, editorModel.displayMode != .player,
              !editorModel.configuration.isTileEditor,
              editorModel.editEntries.entries.isEmpty,
              let copy = editorModel.workingCopy else { return false }
        let scale = max(editorModel.viewport.transform.scale, 0.0001)
        guard let entryId = MapStructureHitTest.structureId(
            at: editorModel.contentPoint(fromViewport: location),
            in: copy.entries,
            tolerance: Self.structureTapSlop / scale
        ), let entry = copy.entries.first(where: { $0.id == entryId }) else { return false }
        editorModel.setDrawingType(entry.roomType)
        beginEditingEntry(entryId, editorModel: editorModel)
        return true
    }

    /// Makes a wall, door or window higher (`higher`) or lower by one step, as an undoable step of the editor.
    /// - Returns: whether the height changed.
    @MainActor
    @discardableResult
    func stepStructureHeight(higher: Bool, entryId: UUID, editorModel: MapEditorSession) -> Bool {
        stepStructureHeight(higher: higher, entryIds: [entryId], editorModel: editorModel)
    }

    /// Makes several walls, doors or windows higher or lower by one step each, as one undoable step of the editor. Each is
    /// stepped from its own height, so walls of different heights stay different.
    /// - Returns: whether a height changed.
    @MainActor
    @discardableResult
    func stepStructureHeight(higher: Bool, entryIds: [UUID], editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        // The outline being edited goes into the working copy first, so the entries read below have it.
        synchronizeWorkingCopy(editorModel: editorModel)
        var changed = false
        for entryId in entryIds {
            guard var entry = copy.entries.first(where: { $0.id == entryId }), entry.isStructure else { continue }
            let current = MapStructureShape.height(of: entry, forCanvas: editorModel.canvasSize)
            entry.standingHeight = higher ? current * MapStructureShape.heightStep : current / MapStructureShape.heightStep
            store(entry, in: copy, editorModel: editorModel)
            changed = true
        }
        guard changed else { return false }
        return recordMutation(
            String(localized: "Change structure height", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Sets or removes the texture photo of a wall, door or window, as an undoable step of the editor.
    /// - Returns: whether the texture changed.
    @MainActor
    @discardableResult
    func setStructureTexture(_ photoId: UUID?, entryId: UUID, editorModel: MapEditorSession) -> Bool {
        setStructureTexture(photoId, entryIds: [entryId], editorModel: editorModel)
    }

    /// Sets or removes the texture of several walls, doors or windows at once, as one undoable step of the editor.
    /// - Returns: whether a texture changed.
    @MainActor
    @discardableResult
    func setStructureTexture(_ photoId: UUID?, entryIds: [UUID], editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        var changed = false
        for entryId in entryIds {
            guard var entry = copy.entries.first(where: { $0.id == entryId }),
                  entry.isStructure, entry.textureId != photoId else { continue }
            entry.textureId = photoId
            store(entry, in: copy, editorModel: editorModel)
            changed = true
        }
        guard changed else { return false }
        return recordMutation(
            photoId == nil
                ? String(localized: "Remove structure texture", bundle: .module)
                : String(localized: "Change structure texture", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Sets or removes the floor texture of a room, as an undoable step of the editor: a texture of the app or a Photo, drawn
    /// inside the room's outline on the 2D map and on the 3D table.
    /// - Returns: whether the texture changed.
    @MainActor
    @discardableResult
    func setFloorTexture(_ photoId: UUID?, entryId: UUID, editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard var entry = copy.entries.first(where: { $0.id == entryId }),
              entry.isRoom, entry.textureId != photoId else { return false }
        entry.textureId = photoId
        store(entry, in: copy, editorModel: editorModel)
        return recordMutation(
            photoId == nil
                ? String(localized: "Remove floor texture", bundle: .module)
                : String(localized: "Change floor texture", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Deletes a room, as an undoable step of the editor.
    /// - Returns: whether it was deleted.
    @MainActor
    @discardableResult
    func deleteRoom(entryId: UUID, editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy,
              copy.entries.contains(where: { $0.id == entryId && $0.isRoom }) else { return false }
        if editorModel.editEntries.entries.first?.id == entryId {
            // Nothing of it is left to flush into the working copy.
            editorModel.editEntries.resetEntries(mapId: copy.id, entries: [])
            editController.editorModel.sheetEditorModel.entryId = nil
        }
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.entries.removeAll { $0.id == entryId }
        if editorModel.focusId == entryId {
            editorModel.focusId = copy.entries.first(where: \.focused)?.id
        }
        syncDisplayEntries(from: copy, editorModel: editorModel)
        return recordMutation(
            String(localized: "Delete room", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Deletes a wall, door or window, as an undoable step of the editor.
    /// - Returns: whether it was deleted.
    @MainActor
    @discardableResult
    func deleteStructure(entryId: UUID, editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy,
              copy.entries.contains(where: { $0.id == entryId && $0.isStructure }) else { return false }
        if editorModel.editEntries.entries.first?.id == entryId {
            // Nothing of it is left to flush into the working copy.
            editorModel.editEntries.resetEntries(mapId: copy.id, entries: [])
            editController.editorModel.sheetEditorModel.entryId = nil
        }
        synchronizeWorkingCopy(editorModel: editorModel)
        // A suggested wall that is deleted was not wanted: it is not suggested again.
        editorModel.wallSuggestions.noteDeleted(entryId)
        copy.entries.removeAll { $0.id == entryId }
        syncDisplayEntries(from: copy, editorModel: editorModel)
        return recordMutation(
            String(localized: "Delete structure", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Deletes several walls, doors or windows at once, as one undoable step of the editor.
    /// - Returns: whether any was deleted.
    @MainActor
    @discardableResult
    func deleteStructures(entryIds: [UUID], editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy else { return false }
        let ids = Set(entryIds)
        guard copy.entries.contains(where: { ids.contains($0.id) && $0.isStructure }) else { return false }
        if let edited = editorModel.editEntries.entries.first?.id, ids.contains(edited) {
            editorModel.editEntries.resetEntries(mapId: copy.id, entries: [])
            editController.editorModel.sheetEditorModel.entryId = nil
        }
        synchronizeWorkingCopy(editorModel: editorModel)
        for id in ids { editorModel.wallSuggestions.noteDeleted(id) }
        copy.entries.removeAll { ids.contains($0.id) && $0.isStructure }
        editorModel.selectStructures([])
        syncDisplayEntries(from: copy, editorModel: editorModel)
        return recordMutation(
            String(localized: "Delete structures", bundle: .module),
            editorModel: editorModel
        )
    }

    /// Picks all walls (`type` `.wall`) or doors (`.door`) along a room together: the editor switches to that type, puts the
    /// room down, and highlights them, so the toolbar's texture and height actions reach every one of them.
    /// - Returns: how many were picked.
    @MainActor
    @discardableResult
    func selectStructures(of type: MapRoomType, alongRoom roomId: UUID, editorModel: MapEditorSession) -> Int {
        guard editorModel.mapMode == .edit, type == .wall || type == .door || type == .window,
              let copy = editorModel.workingCopy else { return 0 }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard let room = copy.entries.first(where: { $0.id == roomId && $0.isRoom }) else { return 0 }
        let ids = MapRoomStructures.ids(
            of: type,
            along: room.coordinates,
            in: copy.entries,
            fallbackThickness: MapStructureShape.defaultThickness(forCanvas: editorModel.canvasSize)
        )
        // The room is put down and the type switched first: both clear the selection.
        changeDrawingType(type, editorModel: editorModel)
        endEditingEntry(editorModel: editorModel)
        editorModel.selectStructures(ids)
        return ids.count
    }

    /// Writes an edited entry into the working copy, and into the editor's copy when it is the entry being edited, so the
    /// next outline commit does not write the old field values back.
    @MainActor
    func store(_ entry: MapEntryModel, in copy: MapModel, editorModel: MapEditorSession) {
        copy[entry.id] = entry
        if editorModel.editEntries.entries.first?.id == entry.id {
            editorModel.editEntries.setEntry(entry: entry)
        }
        syncDisplayEntries(from: copy, editorModel: editorModel)
    }
}
