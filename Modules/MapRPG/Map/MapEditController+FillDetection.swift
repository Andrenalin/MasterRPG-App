// @copyright André Trettin

import CoreGraphics
import Foundation

// The fill tool: after the picture is prepared, a tap into a room fills it and shows its outline
// with pins over the map. Nothing is added to the map.

extension MapEditController {
    /// The longest edge, in pixels, of the bitmap handed to the filler.
    private static let fillBitmapSize: CGFloat = 1536

    /// Turns the tool on and prepares the map picture.
    @MainActor
    func startRoomFill(editorModel: MapEditorSession) {
        let fill = editorModel.fillDetection
        guard editorModel.canFillRooms else { return }
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.wallDetection.reset()
        editorModel.sampleDetection.reset()
        fill.begin()

        guard let bitmap = editorModel.image.roomDetectionBitmap(maxPixelSize: Self.fillBitmapSize) else {
            fill.fail()
            return
        }
        let degrees = editorModel.photoDegrees
        let canvasSize = editorModel.canvasSize
        fill.task = Task {
            let picture = await MapRoomFiller.prepare(image: bitmap, degrees: degrees, canvasSize: canvasSize)
            guard !Task.isCancelled, fill.phase == .preparing else { return }
            if let picture {
                fill.ready(with: picture)
            } else {
                fill.fail()
            }
        }
    }

    /// Fills the room at the tapped point (viewport coordinates).
    @MainActor
    func fillRoom(atViewport location: CGPoint, editorModel: MapEditorSession) {
        let fill = editorModel.fillDetection
        guard fill.isReady, let picture = fill.picture else { return }
        let seed = editorModel.contentPoint(fromViewport: location)
        let tolerance = fill.tolerance
        let previous = fill.task
        fill.task = Task {
            await previous?.value
            let room = await MapRoomFiller.fill(in: picture, at: seed, tolerance: tolerance)
            guard !Task.isCancelled, fill.isReady else { return }
            fill.add(seed: seed, room: room)
        }
    }

    /// Fills all the rooms again with the tolerance now set.
    @MainActor
    func refillRooms(editorModel: MapEditorSession) {
        let fill = editorModel.fillDetection
        guard fill.isReady, let picture = fill.picture, !fill.seeds.isEmpty else { return }
        let seeds = fill.seeds
        let tolerance = fill.tolerance
        fill.task?.cancel()
        fill.task = Task {
            var rooms: [MapFilledRoom] = []
            var kept: [CGPoint] = []
            for seed in seeds {
                guard !Task.isCancelled else { return }
                if let room = await MapRoomFiller.fill(in: picture, at: seed, tolerance: tolerance) {
                    rooms.append(room)
                    kept.append(seed)
                }
            }
            guard !Task.isCancelled, fill.isReady else { return }
            fill.replace(seeds: kept, rooms: rooms)
        }
    }

    @MainActor
    func clearFilledRooms(editorModel: MapEditorSession) {
        editorModel.fillDetection.clearRooms()
    }

    /// Turns the tool off and removes the rooms it showed.
    @MainActor
    func dismissRoomFill(editorModel: MapEditorSession) {
        editorModel.fillDetection.reset()
    }
}
