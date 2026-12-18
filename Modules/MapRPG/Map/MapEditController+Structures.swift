// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// The walls, doors and windows of a map: selecting one on the canvas and giving it a texture.

extension MapEditController {
    /// How close to a wall, door or window a tap counts as on it, in points on the screen. They are thin.
    static let structureTapSlop: CGFloat = 14

    /// Selects the wall, door or window under a tap in the editor, which opens its action menu.
    /// - Returns: whether a structure was hit; `false` while a room is being edited, so its points keep the tap.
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
        ) else { return false }
        editorModel.selectedStructureId = entryId
        return true
    }

    /// A tap while the editor draws walls, doors or windows: the first tap sets where a piece starts, the next one ends it and
    /// starts the next piece there, so walls chain into a room's outline. Changing the type ends the chain.
    /// - Returns: the new entry's id when this tap finished a piece.
    @MainActor
    @discardableResult
    func drawStructurePoint(atViewport location: CGPoint, editorModel: MapEditorSession) -> UUID? {
        guard editorModel.mapMode == .edit, editorModel.drawsStructures,
              let copy = editorModel.workingCopy else { return nil }
        let point = editorModel.contentPoint(fromViewport: location)
        guard let start = editorModel.pendingStructureStart else {
            editorModel.pendingStructureStart = point
            return nil
        }
        let thickness = MapStructureShape.defaultThickness(forCanvas: editorModel.canvasSize)
        let corners = MapStructureShape.rectangle(from: start, to: point, thickness: thickness)
        // A tap on the start again is no piece; the start stays.
        guard !corners.isEmpty else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        let entry = MapEntryModel(
            id: UUID(),
            name: "",
            content: "",
            coordinates: corners,
            roomType: editorModel.drawingType,
            standingHeight: MapStructureShape.defaultHeight(for: editorModel.drawingType, forCanvas: editorModel.canvasSize),
            displayState: DisplayStateMask.groupHidden.rawValue
        )
        copy.entries.append(entry)
        editorModel.pendingStructureStart = point
        syncDisplayEntries(from: copy, editorModel: editorModel)
        recordMutation(
            String(localized: "Draw structure", bundle: .module),
            editorModel: editorModel
        )
        return entry.id
    }

    /// Makes a wall, door or window higher (`higher`) or lower by one step, as an undoable step of the editor.
    /// - Returns: whether the height changed.
    @MainActor
    @discardableResult
    func stepStructureHeight(higher: Bool, entryId: UUID, editorModel: MapEditorSession) -> Bool {
        guard let copy = editorModel.workingCopy,
              var entry = copy.entries.first(where: { $0.id == entryId }),
              entry.isStructure else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        let current = MapStructureShape.height(of: entry, forCanvas: editorModel.canvasSize)
        entry.standingHeight = higher ? current * MapStructureShape.heightStep : current / MapStructureShape.heightStep
        copy[entryId] = entry
        syncDisplayEntries(from: copy, editorModel: editorModel)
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
        guard let copy = editorModel.workingCopy,
              var entry = copy.entries.first(where: { $0.id == entryId }),
              entry.isStructure, entry.textureId != photoId else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        entry.textureId = photoId
        copy[entryId] = entry
        syncDisplayEntries(from: copy, editorModel: editorModel)
        return recordMutation(
            photoId == nil
                ? String(localized: "Remove structure texture", bundle: .module)
                : String(localized: "Change structure texture", bundle: .module),
            editorModel: editorModel
        )
    }
}
