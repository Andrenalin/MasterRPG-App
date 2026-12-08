// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Wall picking: walls and doors found from examples")
struct MapWallSampleDetectorTests {
    private static let width = 600
    private static let height = 400
    private static let wallColor: (UInt8, UInt8, UInt8) = (60, 50, 45)
    private static let doorColor: (UInt8, UInt8, UInt8) = (150, 90, 40)

    /// Two rooms side by side in a white surrounding: outer walls from (50, 50) to (550, 350) and
    /// a divider at x = 297, all 6 pixels thick. The divider has a doorway of 40 pixels at y = 180
    /// to 220, filled with a door of another color if `door` is set. Over the floor lies a
    /// separate speck of the wall's color that touches no wall.
    private static func picture(door: Bool = true, speck: Bool = true) -> MapFillPicture {
        var rgb = [UInt8](repeating: 235, count: width * height * 3)
        func paint(x: Int, y: Int, width rectWidth: Int, height rectHeight: Int, _ color: (UInt8, UInt8, UInt8)) {
            for row in max(0, y)..<min(height, y + rectHeight) {
                for column in max(0, x)..<min(width, x + rectWidth) {
                    let index = (row * width + column) * 3
                    rgb[index] = color.0
                    rgb[index + 1] = color.1
                    rgb[index + 2] = color.2
                }
            }
        }
        paint(x: 50, y: 50, width: 506, height: 306, wallColor)
        paint(x: 56, y: 56, width: 494, height: 294, (140, 130, 120))
        paint(x: 297, y: 50, width: 6, height: 306, wallColor)
        paint(x: 297, y: 180, width: 6, height: 40, door ? doorColor : (140, 130, 120))
        if speck {
            paint(x: 120, y: 120, width: 20, height: 20, wallColor)
        }
        return MapRoomFiller.prepare(
            rgb: rgb,
            width: width,
            height: height,
            canvasSize: CGSize(width: width, height: height),
            medianRadius: MapWallSampleDetector.medianRadius
        )!
    }

    private static let wallTap = MapWallSample(kind: .wall, seed: CGPoint(x: 300, y: 100))
    private static let doorTap = MapWallSample(kind: .door, seed: CGPoint(x: 300, y: 200))

    private func value(_ detection: MapWallDetection, _ x: Int, _ y: Int) -> UInt8 {
        detection.mask[y * detection.width + x]
    }

    @Test("A tap on a wall finds the connected walls of that color, and nothing else")
    func wallTapFindsTheWallNetwork() {
        let detection = MapWallSampleDetector.findWalls(in: Self.picture(), samples: [Self.wallTap], tolerance: 1)

        #expect(value(detection, 300, 100) == MapWallDetection.wall)
        #expect(value(detection, 52, 200) == MapWallDetection.wall)
        #expect(value(detection, 300, 348) == MapWallDetection.wall)
        // The floor, and the speck of the same color that no wall connects to.
        #expect(value(detection, 150, 250) == MapWallDetection.free)
        #expect(value(detection, 128, 128) == MapWallDetection.free)
        // The door has another color.
        #expect(value(detection, 300, 200) == MapWallDetection.free)
    }

    @Test("A door closes the doorway, so the two rooms are separate; without one they are a single room")
    func doorSeparatesTheRooms() {
        let picture = Self.picture()
        let withoutDoor = MapWallSampleDetector.findWalls(in: picture, samples: [Self.wallTap], tolerance: 1)
        let withDoor = MapWallSampleDetector.findWalls(in: picture, samples: [Self.wallTap, Self.doorTap], tolerance: 1)

        #expect(withoutDoor.rooms.count == 1)
        #expect(withDoor.rooms.count == 2)
        #expect(value(withDoor, 300, 200) == MapWallDetection.door)
        #expect(value(withDoor, 300, 100) == MapWallDetection.wall)
    }

    @Test("A tap on the speck marks the speck as well")
    func tapsAddMoreWalls() {
        let samples = [Self.wallTap, MapWallSample(kind: .wall, seed: CGPoint(x: 130, y: 130))]
        let detection = MapWallSampleDetector.findWalls(in: Self.picture(), samples: samples, tolerance: 1)

        #expect(value(detection, 128, 128) == MapWallDetection.wall)
        #expect(value(detection, 300, 100) == MapWallDetection.wall)
    }

    @Test("A larger tolerance finds at least as many wall pixels")
    func toleranceGrowsTheWalls() {
        let picture = Self.picture()
        let tight = MapWallSampleDetector.findWalls(in: picture, samples: [Self.wallTap], tolerance: 0.4)
        let loose = MapWallSampleDetector.findWalls(in: picture, samples: [Self.wallTap], tolerance: 2.5)

        #expect(tight.wallPixelCount > 0)
        #expect(loose.wallPixelCount >= tight.wallPixelCount)
    }

    @Test("The rooms are in the map's coordinates, not the picture's")
    func usesContentCoordinates() throws {
        let small = Self.picture()
        let picture = MapFillPicture(width: small.width, height: small.height, pixels: small.pixels, canvasSize: CGSize(width: 1200, height: 800))
        let samples = [
            MapWallSample(kind: .wall, seed: CGPoint(x: 600, y: 200)),
            MapWallSample(kind: .door, seed: CGPoint(x: 600, y: 400))
        ]
        let detection = MapWallSampleDetector.findWalls(in: picture, samples: samples, tolerance: 1)
        let bounds = try #require(detection.rooms.compactMap(\.polygon.bounds).min { $0.minX < $1.minX })

        #expect(bounds.minX >= 100 && bounds.maxX <= 600)
    }

    @Test("A tap outside the picture or no sample finds nothing")
    func nothingToFind() {
        let picture = Self.picture()

        #expect(MapWallSampleDetector.findWalls(in: picture, samples: [], tolerance: 1).isEmpty)
        #expect(MapWallSampleDetector.findWalls(
            in: picture,
            samples: [MapWallSample(kind: .wall, seed: CGPoint(x: -20, y: 10))],
            tolerance: 1
        ).isEmpty)
    }
}

@MainActor
@Suite("Wall picking in the editor", .serialized)
struct MapWallSampleEditorTests {
    private func makeSession(displayMode: MapDisplayMode = .master, isTileEditor: Bool = false) -> (MapEditController, MapEditorSession) {
        let map = MapModel(
            id: UUID(),
            name: "Wall Pick Test Map",
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 400,
            height: 200,
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: displayMode, isTileEditor: isTileEditor)
        )
        return (controller, session)
    }

    @Test("Without a usable picture the tool reports that the map could not be analyzed")
    func noPictureFails() {
        let (controller, session) = makeSession()
        #expect(session.canSampleWalls)

        controller.startWallSampling(editorModel: session)

        #expect(session.sampleDetection.phase == .failed)
        #expect(session.sampleDetection.isVisible)
        controller.dismissWallSampling(editorModel: session)
        #expect(session.sampleDetection.phase == .idle)
        #expect(!session.sampleDetection.isVisible)
    }

    @Test("No wall picking in the player display mode or the tile editor")
    func gatedByTheEditorMode() {
        #expect(!makeSession(displayMode: .player).1.canSampleWalls)
        #expect(!makeSession(isTileEditor: true).1.canSampleWalls)
    }

    @Test("The model keeps the samples, takes the last one back and forgets them on clear")
    func modelKeepsSamples() throws {
        let model = MapWallSampleDetectionModel()
        let picture = try #require(MapRoomFiller.prepare(
            rgb: [UInt8](repeating: 128, count: 16 * 16 * 3),
            width: 16,
            height: 16,
            canvasSize: CGSize(width: 16, height: 16)
        ))
        model.begin()
        #expect(model.phase == .preparing)
        #expect(!model.isReady)
        model.ready(with: picture)
        #expect(model.isReady)

        model.add(MapWallSample(kind: .wall, seed: CGPoint(x: 1, y: 1)))
        model.add(MapWallSample(kind: .door, seed: CGPoint(x: 5, y: 5)))
        #expect(model.samples.map(\.kind) == [.wall, .door])

        #expect(model.removeLastSample())
        #expect(model.samples.map(\.kind) == [.wall])

        model.clearSamples()
        #expect(model.samples.isEmpty)
        #expect(!model.removeLastSample())
        #expect(model.isReady)
    }

    @Test("Starting another detection turns the wall picking off, and the other way round")
    func toolsReplaceEachOther() {
        let (controller, session) = makeSession()
        controller.startWallSampling(editorModel: session)
        #expect(session.sampleDetection.isVisible)

        controller.startWallDetection(editorModel: session)
        #expect(!session.sampleDetection.isVisible)

        controller.startWallSampling(editorModel: session)
        controller.startRoomFill(editorModel: session)
        #expect(!session.sampleDetection.isVisible)
        #expect(session.fillDetection.isVisible)

        controller.startWallSampling(editorModel: session)
        #expect(session.sampleDetection.isVisible)
        #expect(!session.fillDetection.isVisible)
    }
}
#endif
