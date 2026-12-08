// @copyright André Trettin

import CoreGraphics
import Foundation

// The wall picking tool: after the picture is prepared, the user taps on a wall or a door (as
// often as needed); the walls with that color are found, then the rooms between them, and shown
// over the map. Nothing is added to the map.

extension MapEditController {
    /// The longest edge, in pixels, of the bitmap handed to the detector.
    private static let wallSampleBitmapSize: CGFloat = 1536

    /// Turns the tool on and prepares the map picture.
    @MainActor
    func startWallSampling(editorModel: MapEditorSession) {
        let sampling = editorModel.sampleDetection
        guard editorModel.canSampleWalls else { return }
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.wallDetection.reset()
        editorModel.fillDetection.reset()
        sampling.begin()

        guard let bitmap = editorModel.image.roomDetectionBitmap(maxPixelSize: Self.wallSampleBitmapSize) else {
            sampling.fail()
            return
        }
        let degrees = editorModel.photoDegrees
        let canvasSize = editorModel.canvasSize
        sampling.task = Task {
            let picture = await MapWallSampleDetector.prepare(image: bitmap, degrees: degrees, canvasSize: canvasSize)
            guard !Task.isCancelled, sampling.phase == .preparing else { return }
            if let picture {
                sampling.ready(with: picture)
            } else {
                sampling.fail()
            }
        }
    }

    /// Adds the tapped point (viewport coordinates) as a wall or a door, as set in the bar.
    @MainActor
    func addWallSample(atViewport location: CGPoint, editorModel: MapEditorSession) {
        let sampling = editorModel.sampleDetection
        guard sampling.isReady else { return }
        let seed = editorModel.contentPoint(fromViewport: location)
        guard seed.x >= 0, seed.y >= 0,
              seed.x < editorModel.mapCanvasSize.width, seed.y < editorModel.mapCanvasSize.height else { return }
        sampling.add(MapWallSample(kind: sampling.kind, seed: seed))
        findWallsFromSamples(editorModel: editorModel)
    }

    /// Takes the last sample back.
    @MainActor
    func removeLastWallSample(editorModel: MapEditorSession) {
        let sampling = editorModel.sampleDetection
        guard sampling.removeLastSample() else { return }
        findWallsFromSamples(editorModel: editorModel)
    }

    /// Finds the walls and rooms again, from all the samples and the tolerance now set.
    @MainActor
    func findWallsFromSamples(editorModel: MapEditorSession) {
        let sampling = editorModel.sampleDetection
        guard sampling.isReady, let picture = sampling.picture else { return }
        let samples = sampling.samples
        guard !samples.isEmpty else {
            sampling.clearSamples()
            return
        }
        let tolerance = sampling.tolerance
        sampling.task?.cancel()
        sampling.startCalculating()
        sampling.task = Task {
            let detection = await MapWallSampleDetector.detect(in: picture, samples: samples, tolerance: tolerance)
            guard !Task.isCancelled, sampling.isReady else { return }
            sampling.show(detection)
        }
    }

    @MainActor
    func clearWallSamples(editorModel: MapEditorSession) {
        editorModel.sampleDetection.clearSamples()
    }

    /// Turns the tool off and removes what it showed.
    @MainActor
    func dismissWallSampling(editorModel: MapEditorSession) {
        editorModel.sampleDetection.reset()
    }
}
