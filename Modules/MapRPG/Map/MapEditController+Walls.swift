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

// Suggesting the next wall. A wall is often followed by more walls of the same look that join it. While the user draws walls,
// the editor looks in the map picture for what is like the last one (`MapWallSuggester`), and `+` adds the nearest of
// those as the next wall instead of an empty one.

extension MapEditController {
    /// What to look for: the last wall the user drew or is drawing, and the outlines of everything that is a wall, door or
    /// window already. `nil` when the editor does not draw walls or no wall has a shape yet.
    @MainActor
    func wallSuggestionRequest(editorModel: MapEditorSession) -> MapWallSuggestionRequest? {
        guard editorModel.drawingType == .wall, editorModel.mapMode == .edit, editorModel.displayMode != .player,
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
        let walls = outlines.filter { $0.type == .wall && $0.polygon.count >= 3 }
        guard let seed = walls.first(where: { $0.id == edited?.id }) ?? walls.last else { return nil }
        return MapWallSuggestionRequest(
            seed: seed.polygon,
            covered: outlines.filter { $0.id != seed.id }.map(\.polygon)
        )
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

    /// What `+` does at the last entry: adds an entry of the type the editor draws and makes it the one being edited. When
    /// the editor draws walls and the picture holds one like the last, the new wall has its outline; the user moves its
    /// needles or deletes it.
    @MainActor
    func addNextEntry(editorModel: MapEditorSession) async -> UUID? {
        let suggestions = editorModel.wallSuggestions
        guard !suggestions.isAdding else { return nil }
        suggestions.isAdding = true
        defer { suggestions.isAdding = false }

        var outline: [CGPoint]?
        if let request = wallSuggestionRequest(editorModel: editorModel),
           let input = wallSearchInput(editorModel: editorModel) {
            outline = await suggestions.suggestion(for: request, input: input)
            // The map may have changed while the picture was read: the outline was found for the old walls.
            if wallSuggestionRequest(editorModel: editorModel) != request { outline = nil }
        }
        guard let entryId = addEntry(coordinates: outline ?? [], editorModel: editorModel) else { return nil }
        if let outline { suggestions.adopt(outline, as: entryId) }
        return entryId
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
