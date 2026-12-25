// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// Furniture placed by hand. The Draw menu's "Furniture" type places the piece picked in the catalog where the map is tapped;
// the piece is then moved and turned with its handles, and sized, doubled or deleted from the toolbar.

extension MapEditController {
    /// How close to a piece a tap counts as on it, in points on the screen: small, so that the next piece can go beside it.
    static let furnitureTapSlop: CGFloat = 4
    /// How much one step of Larger and Smaller changes a piece.
    static let furnitureSizeStep = 1.15
    /// The narrowest and widest a piece is made, in meters.
    static let furnitureWidthRange = 0.2...12.0

    /// How many map units are a meter: what the map says, else by the thickness a wall (15 cm) has on a canvas of this size.
    @MainActor
    static func furnitureScale(of map: MapModel, canvasSize: CGSize) -> Double {
        map.pixelsPerMeter > 0 ? map.pixelsPerMeter : Double(MapStructureShape.defaultThickness(forCanvas: canvasSize)) / 0.15
    }

    /// The period the catalog opens with: the one picked, else the one the map's furniture speaks for.
    @MainActor
    func furniturePeriod(editorModel: MapEditorSession) -> MapPeriod {
        editorModel.furniturePeriod
            ?? MapFurnitureKind.period(of: editorModel.workingCopy?.entries.compactMap(\.furnitureKind) ?? [])
    }

    /// A tap while furniture is drawn: on a piece it picks it (or puts it down again), on the floor it places a new one.
    @MainActor
    func furnitureTap(atViewport location: CGPoint, editorModel: MapEditorSession) {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        let point = editorModel.contentPoint(fromViewport: location)
        let scale = max(editorModel.viewport.transform.scale, 0.0001)
        let editedId = editorModel.editEntries.entries.first?.id
        if let hit = MapStructureHitTest.structureId(
            at: point, in: copy.entries.filter(\.isFurniture), tolerance: Self.furnitureTapSlop / scale
        ) {
            endEditingEntry(editorModel: editorModel)
            if hit != editedId { beginEditingEntry(hit, editorModel: editorModel) }
            return
        }
        placeFurniture(at: point, editorModel: editorModel)
    }

    /// Puts the piece picked in the catalog down at `center` (map units) and picks it, as one undoable step.
    /// - Returns: the id of its entry.
    @MainActor
    @discardableResult
    func placeFurniture(at center: CGPoint, editorModel: MapEditorSession) -> UUID? {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return nil }
        let kind = editorModel.furnitureKind
        let period = furniturePeriod(editorModel: editorModel)
        let scale = Self.furnitureScale(of: copy, canvasSize: editorModel.canvasSize)
        let size = kind.nominalSize
        var entry = MapEntryModel.empty
        entry.roomType = .furniture
        entry.furnitureKind = kind
        entry.name = String(localized: kind.title)
        entry.coordinates = MapFurnitureShape.footprint(center: center, width: size.width * scale, depth: size.depth * scale, angle: 0)
        entry.standingHeight = size.height * scale
        entry.textureId = MapSystemTexture.id(of: kind.texture(in: period))
        entry.displayState = DisplayStateMask.groupHidden.rawValue
        // A light placed by hand burns.
        entry.isShown = kind.lightMeters != nil
        addPiece(entry, to: copy, editorModel: editorModel)
        recordMutation(String(localized: "Add furniture", bundle: .module), editorModel: editorModel)
        return entry.id
    }

    /// Moves a piece so that its middle lies at `center`.
    @MainActor
    @discardableResult
    func moveFurniture(entryId: UUID, to center: CGPoint, editorModel: MapEditorSession) -> Bool {
        changePiece(entryId, editorModel: editorModel, title: String(localized: "Move furniture", bundle: .module)) { entry, _, _ in
            guard let old = MapFurnitureShape.center(of: entry) else { return false }
            entry.coordinates = entry.coordinates.map { CGPoint(x: $0.x + center.x - old.x, y: $0.y + center.y - old.y) }
            return center != old
        }
    }

    /// Turns a piece by `radians` around its middle, clockwise on the screen.
    @MainActor
    @discardableResult
    func rotateFurniture(entryId: UUID, by radians: Double, editorModel: MapEditorSession) -> Bool {
        changePiece(entryId, editorModel: editorModel, title: String(localized: "Rotate furniture", bundle: .module)) { entry, _, _ in
            guard radians != 0, let center = MapFurnitureShape.center(of: entry) else { return false }
            entry.coordinates = MapFurnitureShape.turned(entry.coordinates, by: radians, around: center)
            return true
        }
    }

    /// Makes a piece larger or smaller around its middle, in height too.
    @MainActor
    @discardableResult
    func scaleFurniture(entryId: UUID, by factor: Double, editorModel: MapEditorSession) -> Bool {
        changePiece(entryId, editorModel: editorModel, title: String(localized: "Resize furniture", bundle: .module)) { entry, scale, canvas in
            guard factor > 0, factor != 1, entry.coordinates.count == 4, let center = MapFurnitureShape.center(of: entry) else { return false }
            let width = hypot(entry.coordinates[1].x - entry.coordinates[0].x, entry.coordinates[1].y - entry.coordinates[0].y) / scale
            guard Self.furnitureWidthRange.contains(width * factor) else { return false }
            entry.standingHeight = MapStructureShape.height(of: entry, forCanvas: canvas) * factor
            entry.coordinates = entry.coordinates.map {
                CGPoint(x: center.x + ($0.x - center.x) * factor, y: center.y + ($0.y - center.y) * factor)
            }
            return true
        }
    }

    /// A second piece like this one beside it, picked in its place.
    @MainActor
    @discardableResult
    func duplicateFurniture(entryId: UUID, editorModel: MapEditorSession) -> UUID? {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard let original = copy.entries.first(where: { $0.id == entryId && $0.isFurniture }),
              let bounds = original.coordinates.bounds else { return nil }
        let step = bounds.width + Self.furnitureScale(of: copy, canvasSize: editorModel.canvasSize) * 0.1
        var entry = MapEntryModel.empty
        entry.roomType = .furniture
        entry.furnitureKind = original.furnitureKind
        entry.name = original.name
        entry.content = original.content
        entry.coordinates = original.coordinates.map { CGPoint(x: $0.x + step, y: $0.y) }
        entry.standingHeight = original.standingHeight
        entry.standingBase = original.standingBase
        entry.textureId = original.textureId
        entry.displayState = original.displayState
        entry.isShown = original.isShown
        addPiece(entry, to: copy, editorModel: editorModel)
        recordMutation(String(localized: "Add furniture", bundle: .module), editorModel: editorModel)
        return entry.id
    }

    /// Lights a light of the map that is out, or puts out one that burns: how the map begins in a game.
    @MainActor
    @discardableResult
    func toggleLight(entryId: UUID, editorModel: MapEditorSession) -> Bool {
        let title = String(localized: "Switch light", bundle: .module)
        return changePiece(entryId, editorModel: editorModel, title: title) { entry, _, _ in
            guard entry.isLightSource else { return false }
            entry.isShown.toggle()
            return true
        }
    }

    @MainActor
    private func addPiece(_ entry: MapEntryModel, to copy: MapModel, editorModel: MapEditorSession) {
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.entries.append(entry)
        editController.editorModel.sheetEditorModel.entryId = entry.id
        editorModel.editEntries.resetEntries(mapId: copy.id, entries: [entry])
        syncDisplayEntries(from: copy, editorModel: editorModel)
    }

    /// Changes one piece as an undoable step; `change` gets the map units per meter and the canvas, and says whether it did.
    @MainActor
    private func changePiece(
        _ entryId: UUID, editorModel: MapEditorSession, title: String,
        change: (inout MapEntryModel, Double, CGSize) -> Bool
    ) -> Bool {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard var entry = copy.entries.first(where: { $0.id == entryId && $0.isFurniture }) else { return false }
        guard change(&entry, Self.furnitureScale(of: copy, canvasSize: editorModel.canvasSize), editorModel.canvasSize) else { return false }
        store(entry, in: copy, editorModel: editorModel)
        return recordMutation(title, editorModel: editorModel)
    }
}
