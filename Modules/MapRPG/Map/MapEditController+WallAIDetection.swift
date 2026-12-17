// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import GeneratorRPG

// A test of the AI wall finder: the map picture is sent to the Private Cloud Compute model, which
// traces the walls as straight segments. They are shown like the walls of the wall detection
// (same overlay and bar, so they can be compared with it and saved).

extension MapEditController {
    /// Whether this system has the model at all.
    static var canFindWallsWithAI: Bool {
        if #available(anyAppleOS 27.0, *) { true } else { false }
    }

    /// Sends the map picture to the model and shows the walls it traces over the map.
    @MainActor
    func startAIWallDetection(editorModel: MapEditorSession) {
        guard #available(anyAppleOS 27.0, *), editorModel.canDetectWalls else { return }
        let detection = editorModel.wallDetection
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.fillDetection.reset()
        editorModel.sampleDetection.reset()
        detection.begin()

        guard let bitmap = editorModel.image.roomDetectionBitmap(maxPixelSize: CGFloat(MapWallAIFinder.maximumPixelSize)) else {
            detection.fail()
            return
        }
        let degrees = editorModel.photoDegrees
        let canvasSize = editorModel.canvasSize
        detection.analysisTask = Task {
            guard let picture = await MapWallAIDetector.picture(
                image: bitmap,
                degrees: degrees,
                canvasSize: canvasSize,
                maximumPixelSize: MapWallAIFinder.maximumPixelSize
            ) else {
                if !Task.isCancelled, detection.isAnalyzing { detection.fail() }
                return
            }
            do {
                let result = try await MapWallAIFinder().findWalls(in: picture)
                guard !Task.isCancelled, detection.isAnalyzing else { return }
                let walls = MapWallAIDetector.detection(for: result.segments, canvasSize: canvasSize)
                if walls.polygons.isEmpty {
                    detection.fail()
                } else {
                    detection.show(walls, note: [result.wallStyle, result.layout].joined(separator: " "))
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, detection.isAnalyzing else { return }
                detection.fail(message: error.localizedDescription)
            }
        }
    }
}

#endif
