// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI

// Room detection: the map picture is analysed once, then the rooms found are suggested one by
// one as the room being edited, so its pins can be moved before it is accepted.

extension MapEditController {
    /// The longest edge, in pixels, of the bitmap handed to the detector.
    private static let detectionBitmapSize: CGFloat = 1536

    /// Starts a run: analyses the map picture, then suggests the first room.
    @MainActor
    func startRoomDetection(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard editorModel.canDetectRooms, let copy = editorModel.workingCopy else { return }
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        // The room being edited is flushed and deselected: the suggestions take its place.
        leaveActiveEntry(of: copy, editorModel: editorModel)
        detection.begin()

        guard let bitmap = editorModel.image.roomDetectionBitmap(maxPixelSize: Self.detectionBitmapSize) else {
            detection.fail()
            return
        }
        let degrees = editorModel.photoDegrees
        let canvasSize = editorModel.canvasSize
        detection.analysisTask = Task {
            let analysis = await MapRoomDetector.analyze(image: bitmap, degrees: degrees, canvasSize: canvasSize)
            guard !Task.isCancelled, detection.phase == .analyzing else { return }
            detection.setAnalysis(analysis)
            presentNextSuggestion(editorModel: editorModel)
        }
    }

    /// Keeps the suggested room (as the pins are now) with the walls and doors around it, as one
    /// undo step, and suggests the next room.
    @MainActor
    func acceptRoomSuggestion(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard detection.phase == .reviewing,
              let suggestion = detection.suggestion,
              let copy = editorModel.workingCopy,
              copy.entries.contains(where: { $0.id == suggestion.entryId }) else { return }
        // The room as the user moved its pins.
        synchronizeWorkingCopy(editorModel: editorModel)

        let tolerance = Self.wallTolerance(for: editorModel.canvasSize)
        var walls = copy.walls
        for segment in suggestion.candidate.walls where segment.length > tolerance {
            Self.appendDetectedWall(segment, doorType: .none, to: &walls, tolerance: tolerance)
        }
        for segment in suggestion.candidate.doors {
            Self.appendDetectedWall(segment, doorType: .door, to: &walls, tolerance: tolerance)
        }
        copy.walls = walls

        detection.resumeHistory()
        recordMutation(String(localized: "Detect map area", bundle: .module), editorModel: editorModel)
        detection.markAccepted()
        leaveActiveEntry(of: copy, editorModel: editorModel)
        presentNextSuggestion(editorModel: editorModel)
    }

    /// Drops the suggested room and suggests the next one.
    @MainActor
    func skipRoomSuggestion(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard detection.phase == .reviewing, let suggestion = detection.suggestion else { return }
        removeSuggestedEntry(editorModel: editorModel)
        detection.markSkipped(suggestion.candidate.id)
        presentNextSuggestion(editorModel: editorModel)
    }

    /// Ends the run. The rooms accepted so far stay.
    @MainActor
    func stopRoomDetection(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard detection.phase != .idle else { return }
        removeSuggestedEntry(editorModel: editorModel)
        detection.reset()
    }

    /// Closes the result of a finished run.
    @MainActor
    func dismissRoomDetectionResult(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard detection.phase == .finished || detection.phase == .failed else { return }
        detection.reset()
    }

    // MARK: - Suggestions

    @MainActor
    func presentNextSuggestion(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard let copy = editorModel.workingCopy else {
            detection.reset()
            return
        }
        let remaining = detection.analysis.remaining(excluding: copy.entries, skipped: detection.skipped)
        guard let candidate = remaining.first,
              let entryId = insertEntry(coordinates: candidate.polygon, editorModel: editorModel) else {
            leaveActiveEntry(of: copy, editorModel: editorModel)
            detection.finish()
            editorModel.resetZoom()
            return
        }
        detection.show(
            MapRoomDetectionModel.Suggestion(entryId: entryId, candidate: candidate),
            remaining: remaining.count - 1
        )
        if let bounds = candidate.polygon.bounds {
            editorModel.focus(on: bounds)
        }
    }

    /// Takes the suggested room out of the working copy again.
    @MainActor
    private func removeSuggestedEntry(editorModel: MapEditorSession) {
        let detection = editorModel.roomDetection
        guard let suggestion = detection.suggestion else { return }
        detection.clearSuggestion()
        detection.resumeHistory()
        guard let copy = editorModel.workingCopy else { return }
        copy.entries.removeAll { $0.id == suggestion.entryId }
        editorModel.editEntries.resetEntries(mapId: copy.id, entries: [])
        editController.editorModel.sheetEditorModel.entryId = nil
        syncDisplayEntries(from: copy, editorModel: editorModel)
        editorModel.clearSelections()
    }

    /// Flushes the room being edited into the working copy and edits no room.
    @MainActor
    private func leaveActiveEntry(of copy: MapModel, editorModel: MapEditorSession) {
        changeMap(map: copy, currentEntryId: nil, editorModel: editorModel)
        editController.editorModel.sheetEditorModel.entryId = nil
        syncDisplayEntries(from: copy, editorModel: editorModel)
    }

    // MARK: - Walls

    /// Two detected walls closer than this are the same wall: 1 % of the map's short side.
    static func wallTolerance(for canvasSize: CGSize) -> CGFloat {
        max(1, min(canvasSize.width, canvasSize.height) * 0.01)
    }

    static let detectedWallPrefix = "detected:"

    /// Adds the segment as a wall of the map unless a detected wall already runs there (two
    /// rooms share a wall).
    private static func appendDetectedWall(
        _ segment: MapDetectedSegment,
        doorType: MapWallModel.DoorType,
        to walls: inout [MapWallModel],
        tolerance: CGFloat
    ) {
        let isKnown = walls.contains { wall in
            wall.sourceIdentifier.hasPrefix(detectedWallPrefix)
                && wall.doorType == doorType
                && MapDetectedSegment(start: wall.start, end: wall.end)
                    .isDuplicate(of: segment, tolerance: tolerance)
        }
        guard !isKnown else { return }
        walls.append(MapWallModel(
            sourceIdentifier: detectedWallPrefix + UUID().uuidString,
            start: segment.start,
            end: segment.end,
            movementRestriction: .normal,
            sightRestriction: .normal,
            doorType: doorType,
            doorState: .closed
        ))
    }
}
