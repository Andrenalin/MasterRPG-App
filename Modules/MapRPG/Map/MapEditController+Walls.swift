// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
// Only for `AKImage.cgImage`: `AKImage` is the platform's own image type.
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Suggesting walls, doors and windows. A wall is often followed by more walls of the same look that join it, and a door or
// window by others like it. While the user draws one of them, the editor looks in the map picture for what is like the last
// one (`MapWallSuggester`), and `+` puts all it finds up for the user to confirm instead of adding an empty entry.

extension MapEditController {
    /// Whether the editor suggests outlines for entries of `type`.
    static func suggestsOutlines(for type: MapRoomType) -> Bool {
        type == .wall || type == .door || type == .window
    }

    /// What to look for: the last wall, door or window (whichever the editor draws) that the user drew or is drawing, and the
    /// outlines that are not suggested again. `nil` when the editor draws something else or none has a shape yet.
    @MainActor
    func wallSuggestionRequest(editorModel: MapEditorSession) -> MapWallSuggestionRequest? {
        let kind = editorModel.drawingType
        guard Self.suggestsOutlines(for: kind), editorModel.mapMode == .edit, editorModel.displayMode != .player,
              !editorModel.configuration.isTileEditor, let copy = editorModel.workingCopy else { return nil }
        var outlines = copy.entries.filter { $0.isStructure && !$0.isFurniture }.map { (id: $0.id, type: $0.roomType, polygon: $0.coordinates) }
        // The outline being edited is newer than the working copy's.
        let edited = editorModel.editEntries.entries.first
        if let edited, edited.isStructure, !edited.isFurniture {
            if let index = outlines.firstIndex(where: { $0.id == edited.id }) {
                outlines[index].polygon = edited.coordinates
            } else {
                outlines.append((edited.id, edited.roomType, edited.coordinates))
            }
        }
        let shapes = outlines.filter { $0.type == kind && $0.polygon.count >= 3 }
        guard let seed = shapes.first(where: { $0.id == edited?.id }) ?? shapes.last else { return nil }
        // A door or window lies in a wall, so only the doors and windows already there are in its way.
        let inTheWay = outlines.filter { $0.id != seed.id && (kind == .wall || $0.type != .wall) }
        guard kind != .wall else {
            return MapWallSuggestionRequest(kind: kind, seed: seed.polygon, covered: inTheWay.map(\.polygon))
        }
        // A door or window closes a wall, so it needs two walls to be between, and it is never inside a room.
        let walls = outlines.filter { $0.type == .wall && $0.polygon.count >= 3 }.map(\.polygon)
        guard walls.count >= Self.minimumWallsForOpenings else { return nil }
        let rooms = copy.entries.filter { $0.roomType == .room && $0.coordinates.count >= 3 }.map(\.coordinates)
        return MapWallSuggestionRequest(kind: kind, seed: seed.polygon, covered: inTheWay.map(\.polygon), walls: walls, rooms: rooms)
    }

    /// The texture and heights of the shape that a scan looks like (the one being edited, else the last of the drawn type): the
    /// walls, doors or windows the scan finds take them over. `nil` when the editor draws no such type or the shape has none.
    @MainActor
    func wallSuggestionSample(editorModel: MapEditorSession) -> MapWallSample? {
        let kind = editorModel.drawingType
        guard Self.suggestsOutlines(for: kind), let copy = editorModel.workingCopy else { return nil }
        // The entry being edited is newer than the working copy's.
        let edited = editorModel.editEntries.entries.first
        var entries = copy.entries.map { $0.id == edited?.id ? edited ?? $0 : $0 }
        if let edited, !entries.contains(where: { $0.id == edited.id }) { entries.append(edited) }
        let shapes = entries.filter { $0.roomType == kind && $0.isStructure && !$0.isFurniture && $0.coordinates.count >= 3 }
        guard let seed = shapes.first(where: { $0.id == edited?.id }) ?? shapes.last else { return nil }
        return MapWallSample(of: seed)
    }

    /// How many walls a map needs for the editor to look for doors or windows, besides one to look like: two, which a door or
    /// window closes between.
    static let minimumWallsForOpenings = 2

    /// The map picture for the wall search, `nil` when it cannot be read.
    @MainActor
    func wallSearchInput(editorModel: MapEditorSession) -> MapWallSearchInput? {
        guard let image = editorModel.image.wallSearchCGImage else { return nil }
        return MapWallSearchInput(
            image: image,
            canvasSize: editorModel.canvasSize,
            imageSize: editorModel.image.fixedSize,
            degrees: editorModel.photoDegrees
        )
    }

    /// Starts looking for the walls like the last one, unless that was done for the walls as they are.
    @MainActor
    func searchWallSuggestions(editorModel: MapEditorSession) {
        let request = wallSuggestionRequest(editorModel: editorModel)
        editorModel.wallSuggestions.search(request, input: request == nil ? nil : wallSearchInput(editorModel: editorModel))
    }

    /// How many walls a map needs for the editor to look for rooms: more than three, so at least four.
    static let minimumWallsForRooms = 4

    /// What to look for when the editor draws rooms: the walls, doors and windows, which enclose them, and the rooms there
    /// are. `nil` when the editor draws something else, or the map has fewer than `minimumWallsForRooms` walls with a shape.
    @MainActor
    func roomSuggestionRequest(editorModel: MapEditorSession) -> MapRoomSuggestionRequest? {
        guard editorModel.drawingType == .room, editorModel.mapMode == .edit, editorModel.displayMode != .player,
              !editorModel.configuration.isTileEditor, let copy = editorModel.workingCopy else { return nil }
        // The outline being edited is newer than the working copy's.
        let edited = editorModel.editEntries.entries.first
        let entries = copy.entries.map { $0.id == edited?.id ? edited ?? $0 : $0 }
        let structureEntries = entries.filter { $0.isStructure && !$0.isFurniture && $0.coordinates.count >= 3 }
        guard structureEntries.count(where: { $0.roomType == .wall }) >= Self.minimumWallsForRooms else { return nil }
        let structures = structureEntries.map(\.coordinates)
        let doors = structureEntries.filter { $0.roomType == .door }.map(\.coordinates)
        let rooms = entries.filter { $0.roomType == .room && $0.coordinates.count >= 3 }.map(\.coordinates)
        return MapRoomSuggestionRequest(
            structures: structures, rooms: rooms, canvasSize: editorModel.canvasSize,
            doors: doors, hasFill: entries.contains { $0.isFill }
        )
    }

    /// Whether the Scan button can do something for what the editor draws: for a wall the map needs one with a shape to find more
    /// like it, for a door or window one of that type and also two walls, and for rooms more than three walls with a shape.
    @MainActor
    func canScan(editorModel: MapEditorSession) -> Bool {
        switch editorModel.drawingType {
        case .room: roomSuggestionRequest(editorModel: editorModel) != nil
        case .tile: false
        default: wallSuggestionRequest(editorModel: editorModel) != nil
        }
    }

    /// What the Scan button does: starts `scanForSuggestions(editorModel:)` as the task of the suggestion model, so the dialog's
    /// Stop button can end it.
    @MainActor
    func startScan(editorModel: MapEditorSession) {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isScanning, canScan(editorModel: editorModel) else { return }
        suggestions.scanTask = Task { await scanForSuggestions(editorModel: editorModel) }
    }

    /// The dialog's Stop button: ends the scan and closes the dialog. What the scan found so far becomes part of the map.
    @MainActor
    func stopScan(editorModel: MapEditorSession) {
        let suggestions = editorModel.wallSuggestions
        if suggestions.isScanning, (suggestions.scan?.found ?? 0) > 0 {
            takeOverFound(editorModel: editorModel)
        }
        suggestions.endScan()
    }

    /// Makes every pending wall, door, window or room a part of the map, as one undoable step of the editor.
    @MainActor
    private func takeOverFound(editorModel: MapEditorSession) {
        let suggestions = editorModel.wallSuggestions
        guard suggestions.takesOverFound, editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return }
        let entries = suggestions.takeAll()
        guard !entries.isEmpty else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.entries.append(contentsOf: entries)
        syncDisplayEntries(from: copy, editorModel: editorModel)
        recordMutation(String(localized: "Add suggestions", bundle: .module), editorModel: editorModel)
    }

    /// The dialog's OK button, once the scan has put everything up.
    @MainActor
    func dismissScan(editorModel: MapEditorSession) {
        editorModel.wallSuggestions.endScan()
    }

    /// Looks for walls, doors or windows like the one drawn last in the map picture, or for the rooms that the walls, doors and
    /// windows enclose, and puts what it finds up as pending (`MapWallSuggestionModel.pending`), in place of those still
    /// waiting, one after the other, nearest first, with the scan dialog telling how far it is. When the scan is done, what it
    /// found becomes part of the map (`MapWallSuggestionModel.takesOverFound`). The viewport stays where it is.
    /// - Returns: whether anything was put up; `false` when there is nothing to scan from, a scan is running, the scan was
    ///   stopped, or nothing was found.
    @MainActor
    @discardableResult
    func scanForSuggestions(editorModel: MapEditorSession) async -> Bool {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isScanning, canScan(editorModel: editorModel) else { return false }
        let type = editorModel.drawingType
        suggestions.sample = wallSuggestionSample(editorModel: editorModel)
        suggestions.beginScan(as: type)
        let scanId = suggestions.scanId

        let (found, fills) = await findSuggestions(as: type, editorModel: editorModel)
        // The user may have stopped the scan, or started another, while the picture was read.
        guard !Task.isCancelled, suggestions.scanId == scanId else { return false }

        suggestions.beginRevealing(replacingPending: !found.isEmpty || !fills.isEmpty)
        let delay = MapWallSuggestionSearch.revealDelay(count: found.count)
        for outline in found {
            guard !Task.isCancelled, suggestions.scanId == scanId else { return false }
            suggestions.appendPending(outline)
            guard suggestions.pacesReveal else { continue }
            await suggestions.revealWait(delay)
        }
        guard !Task.isCancelled, suggestions.scanId == scanId else { return false }
        suggestions.appendPendingFills(fills)
        takeOverFound(editorModel: editorModel)
        suggestions.finishScan()
        return !found.isEmpty || !fills.isEmpty
    }

    /// The walls, doors or windows like the last one, or the rooms the walls enclose, without those the user removed. Empty
    /// when there is nothing to scan from, or the map changed while the picture was read: what was found belongs to the old one.
    @MainActor
    private func findSuggestions(as type: MapRoomType, editorModel: MapEditorSession) async -> (outlines: [[CGPoint]], fills: [[CGPoint]]) {
        let suggestions = editorModel.wallSuggestions
        if type == .room {
            guard let request = roomSuggestionRequest(editorModel: editorModel) else { return ([], []) }
            let found = await suggestions.roomSuggestions(for: request)
            return roomSuggestionRequest(editorModel: editorModel) == request ? (found.rooms, found.fills) : ([], [])
        }
        guard let request = wallSuggestionRequest(editorModel: editorModel),
              let input = wallSearchInput(editorModel: editorModel) else { return ([], []) }
        let found = await suggestions.suggestions(for: request, input: input)
        return (wallSuggestionRequest(editorModel: editorModel) == request ? found : [], [])
    }

    /// Puts the rooms the walls enclose up at once, without the scan dialog: what switching the editor to rooms does.
    @MainActor
    func suggestRooms(editorModel: MapEditorSession) async {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isScanning, canScan(editorModel: editorModel), editorModel.drawingType == .room else { return }
        let (found, fills) = await findSuggestions(as: .room, editorModel: editorModel)
        guard !found.isEmpty || !fills.isEmpty, editorModel.drawingType == .room, !suggestions.isScanning else { return }
        suggestions.showPending(found, as: .room)
        suggestions.appendPendingFills(fills)
    }

    /// Makes a pending wall a wall of the map, as an undoable step of the editor. The entry being edited stays the one being
    /// edited, unless `edit` is set: then the new wall is, with its needles.
    /// - Returns: whether the wall was added.
    @MainActor
    @discardableResult
    func confirmPendingWall(_ id: UUID, edit: Bool, editorModel: MapEditorSession) -> Bool {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy,
              let entry = editorModel.wallSuggestions.take(id) else { return false }
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.entries.append(entry)
        syncDisplayEntries(from: copy, editorModel: editorModel)
        recordMutation(String(localized: "Add suggestion", bundle: .module), editorModel: editorModel)
        if edit { beginEditingEntry(entry.id, editorModel: editorModel) }
        return true
    }

    /// Takes a pending wall away. It is not suggested again.
    @MainActor
    func removePendingWall(_ id: UUID, editorModel: MapEditorSession) {
        guard editorModel.mapMode == .edit else { return }
        editorModel.wallSuggestions.remove(id)
    }
}

extension AKImage {
    /// The picture's pixels, as the editor draws them (the app decodes a picture upright).
    var wallSearchCGImage: CGImage? {
#if os(macOS)
        cgImage(forProposedRect: nil, context: nil, hints: nil)
#else
        cgImage
#endif
    }
}
