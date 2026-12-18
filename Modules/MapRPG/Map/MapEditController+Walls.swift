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
        var outlines = copy.entries.filter(\.isStructure).map { (id: $0.id, type: $0.roomType, polygon: $0.coordinates) }
        // The outline being edited is newer than the working copy's.
        let edited = editorModel.editEntries.entries.first
        if let edited, edited.isStructure {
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
        return MapWallSuggestionRequest(kind: kind, seed: seed.polygon, covered: inTheWay.map(\.polygon))
    }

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

    /// What to look for when the editor draws rooms: the walls, doors and windows, which enclose them, and the rooms there
    /// are. `nil` when the editor draws something else, or there is no wall, door or window with a shape.
    @MainActor
    func roomSuggestionRequest(editorModel: MapEditorSession) -> MapRoomSuggestionRequest? {
        guard editorModel.drawingType == .room, editorModel.mapMode == .edit, editorModel.displayMode != .player,
              !editorModel.configuration.isTileEditor, let copy = editorModel.workingCopy else { return nil }
        // The outline being edited is newer than the working copy's.
        let edited = editorModel.editEntries.entries.first
        let entries = copy.entries.map { $0.id == edited?.id ? edited ?? $0 : $0 }
        let structures = entries.filter { $0.isStructure && $0.coordinates.count >= 3 }.map(\.coordinates)
        guard !structures.isEmpty else { return nil }
        let rooms = entries.filter { $0.roomType == .room && $0.coordinates.count >= 3 }.map(\.coordinates)
        return MapRoomSuggestionRequest(structures: structures, rooms: rooms, canvasSize: editorModel.canvasSize)
    }

    /// Puts the rooms that the walls, doors and windows enclose up as pending, in place of those still waiting. Called when the
    /// user switches to rooms. Adds no entry.
    /// - Returns: whether rooms were put up.
    @MainActor
    @discardableResult
    func suggestRooms(editorModel: MapEditorSession) async -> Bool {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isAdding, let request = roomSuggestionRequest(editorModel: editorModel) else { return false }
        suggestions.isAdding = true
        defer { suggestions.isAdding = false }
        let found = await suggestions.roomSuggestions(for: request)
        // The map may have changed while the rooms were looked for.
        guard !found.isEmpty, roomSuggestionRequest(editorModel: editorModel) == request else { return false }
        suggestions.showPending(found, as: .room)
        return true
    }

    /// What `+` does at the last entry. When the editor draws walls, doors, windows or rooms and none of that type is waiting
    /// for the user's decision, it looks for more (walls, doors and windows in the picture, from the one drawn last; rooms
    /// between the walls, doors and windows) and puts everything it finds up as pending (`MapWallSuggestionModel.pending`),
    /// which adds no entry. Otherwise (nothing found, some still pending) it adds an empty entry of the type the editor draws
    /// and makes it the one being edited.
    /// - Returns: the entry added, `nil` when suggestions were put up or nothing could be added.
    @MainActor
    func addNextEntry(editorModel: MapEditorSession) async -> UUID? {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isAdding else { return nil }
        suggestions.isAdding = true
        defer { suggestions.isAdding = false }

        if editorModel.drawingType == .room {
            if suggestions.pending(for: .room).isEmpty,
               let request = roomSuggestionRequest(editorModel: editorModel) {
                let found = await suggestions.roomSuggestions(for: request)
                if !found.isEmpty, roomSuggestionRequest(editorModel: editorModel) == request {
                    suggestions.showPending(found, as: .room)
                    return nil
                }
            }
            return addEntry(coordinates: [], editorModel: editorModel)
        }
        if suggestions.pending(for: editorModel.drawingType).isEmpty,
           let request = wallSuggestionRequest(editorModel: editorModel),
           let input = wallSearchInput(editorModel: editorModel) {
            let found = await suggestions.suggestions(for: request, input: input)
            // The map may have changed while the picture was read: the walls were found for the old ones.
            if !found.isEmpty, wallSuggestionRequest(editorModel: editorModel) == request {
                suggestions.showPending(found, as: request.kind)
                return nil
            }
        }
        return addEntry(coordinates: [], editorModel: editorModel)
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
