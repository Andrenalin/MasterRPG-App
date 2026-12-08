// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

// Wall detection: the map picture is analysed and the walls found are marked on the map. The
// room suggestions of `MapEditController+RoomDetection.swift` are not part of it.

extension MapEditController {
    /// The longest edge, in pixels, of the bitmap handed to the detector.
    private static let wallDetectionBitmapSize: CGFloat = 1536

    /// Analyses the map picture and shows the walls found over the map.
    @MainActor
    func startWallDetection(editorModel: MapEditorSession) {
        let detection = editorModel.wallDetection
        guard editorModel.canDetectWalls else { return }
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.fillDetection.reset()
        editorModel.sampleDetection.reset()
        detection.begin()

        guard let bitmap = editorModel.image.roomDetectionBitmap(maxPixelSize: Self.wallDetectionBitmapSize) else {
            detection.fail()
            return
        }
        let degrees = editorModel.photoDegrees
        let canvasSize = editorModel.canvasSize
        detection.analysisTask = Task {
            let result = await MapWallExtractor.extract(image: bitmap, degrees: degrees, canvasSize: canvasSize)
            guard !Task.isCancelled, detection.isAnalyzing else { return }
            if result.polygons.isEmpty {
                detection.fail()
            } else {
                detection.show(result)
            }
        }
    }

    /// Stops the analysis, or removes the overlay. Walls already saved stay.
    @MainActor
    func dismissWallDetection(editorModel: MapEditorSession) {
        editorModel.wallDetection.reset()
    }

    /// How many walls are saved on the map.
    @MainActor
    func savedWallCount(editorModel: MapEditorSession) -> Int {
        editorModel.workingCopy?.entries.count(where: \.isWall) ?? 0
    }

    /// Saves the detected walls on the map as entries next to the rooms, in place of the walls
    /// saved before, as one undo step. The walls are hidden entries: no room list, no fog, no
    /// reveal shows them.
    @MainActor
    func saveDetectedWalls(editorModel: MapEditorSession) {
        let detection = editorModel.wallDetection
        guard detection.phase == .result,
              !detection.detection.polygons.isEmpty,
              let copy = editorModel.workingCopy else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        let walls = detection.detection.polygons.map { polygon in
            MapEntryModel(
                id: UUID(),
                name: "",
                content: "",
                coordinates: polygon,
                isWall: true,
                displayState: DisplayStateMask.groupHidden.rawValue
            )
        }
        copy.entries = copy.entries.filter { !$0.isWall } + walls
        synchronizeRoomPresentation(from: copy, editorModel: editorModel)
        recordMutation(String(localized: "Save walls", bundle: .module), editorModel: editorModel)
        detection.reset()
    }

    /// Removes every wall saved on the map, as one undo step.
    @MainActor
    func removeSavedWalls(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy, copy.entries.contains(where: \.isWall) else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        copy.entries.removeAll(where: \.isWall)
        synchronizeRoomPresentation(from: copy, editorModel: editorModel)
        recordMutation(String(localized: "Remove walls", bundle: .module), editorModel: editorModel)
    }
}
