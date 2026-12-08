// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Wall detection: marking the walls of a map picture")
struct MapWallDetectorTests {
    private func value(_ detection: MapWallDetection, _ x: Int, _ y: Int) -> UInt8 {
        detection.mask[y * detection.width + x]
    }

    @Test("The walls are marked, the floor inside and outside the dungeon is not")
    func marksWallsOnly() {
        let detection = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon())

        #expect(detection.width == 600 && detection.height == 400)
        // Outer walls and the divider.
        #expect(value(detection, 300, 100) == MapWallDetection.wall)
        #expect(value(detection, 52, 200) == MapWallDetection.wall)
        #expect(value(detection, 300, 51) == MapWallDetection.wall)
        #expect(value(detection, 300, 348) == MapWallDetection.wall)
        // Inside the rooms and outside the dungeon.
        #expect(value(detection, 150, 200) == MapWallDetection.free)
        #expect(value(detection, 450, 200) == MapWallDetection.free)
        #expect(value(detection, 10, 10) == MapWallDetection.free)
        #expect(detection.wallPixelCount > 0)
        #expect(!detection.isEmpty)
    }

    @Test("A doorway stays open")
    func doorwayStaysOpen() {
        let open = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon())
        let closed = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon(dividerGap: false))

        #expect(value(open, 300, 196) == MapWallDetection.free)
        #expect(value(closed, 300, 196) == MapWallDetection.wall)
    }

    /// A rendered battle map: the walls, the floor of the rooms and a lighter plaza around the
    /// building are all about equally bright; only the walls have a dark outline. A threshold
    /// on the brightness cannot tell them apart (it marked the plaza instead of the walls).
    private func renderedBuilding() -> MapGrayBitmap {
        var bitmap = MapGrayBitmap(width: 600, height: 400, fill: 70)
        // The lighter plaza around the building, which is no wall.
        bitmap.fill(x: 20, y: 20, width: 560, height: 360, with: 150)
        // The building: a 6 pixel wall band as bright as its floor, outlined dark on both sides.
        bitmap.fill(x: 100, y: 80, width: 400, height: 240, with: 40)
        bitmap.fill(x: 102, y: 82, width: 396, height: 236, with: 100)
        bitmap.fill(x: 104, y: 84, width: 392, height: 232, with: 40)
        bitmap.fill(x: 106, y: 86, width: 388, height: 228, with: 100)
        return bitmap
    }

    @Test("Outlined walls are marked, the lighter plaza and the floor are not")
    func marksOutlinedWallsNotThePlaza() {
        let detection = MapRoomDetector.detectWalls(bitmap: renderedBuilding())

        // The middle of the wall band, left and top.
        #expect(value(detection, 103, 200) == MapWallDetection.wall)
        #expect(value(detection, 300, 83) == MapWallDetection.wall)
        // The floor inside, the plaza and the ground outside.
        #expect(value(detection, 300, 200) == MapWallDetection.free)
        #expect(value(detection, 60, 200) == MapWallDetection.free)
        #expect(value(detection, 5, 5) == MapWallDetection.free)
    }

    @Test("The rooms between the walls are suggested, a doorway does not join them")
    func suggestsTheRooms() {
        let detection = MapRoomDetector.detectWalls(
            bitmap: MapRoomDetectorTests.twoRoomDungeon(),
            canvasSize: CGSize(width: 1200, height: 800)
        )

        #expect(detection.rooms.count == 2)
        guard detection.rooms.count == 2 else { return }
        // In content coordinates (twice the bitmap), the left room first.
        let left = detection.rooms[0].polygon.bounds ?? .zero
        let right = detection.rooms[1].polygon.bounds ?? .zero
        #expect(left.minX >= 100 && left.maxX <= 600)
        #expect(right.minX >= 600 && right.maxX <= 1100)
    }

    @Test("The inside of an outlined building is a room")
    func buildingInsideIsARoom() {
        let detection = MapRoomDetector.detectWalls(bitmap: renderedBuilding())

        let inside = CGRect(x: 100, y: 80, width: 400, height: 240)
        #expect(detection.rooms.contains { room in
            guard let bounds = room.polygon.bounds else { return false }
            return inside.contains(bounds)
        })
    }

    @Test("Small structures are no walls")
    func smallStructuresAreIgnored() {
        var bitmap = MapGrayBitmap(width: 600, height: 400, fill: 200)
        // A piece of furniture: an outlined rectangle of 20 x 12 pixels.
        bitmap.fill(x: 100, y: 100, width: 20, height: 12, with: 30)
        bitmap.fill(x: 102, y: 102, width: 16, height: 8, with: 200)

        #expect(MapRoomDetector.detectWalls(bitmap: bitmap).isEmpty)
    }

    @Test("A faint grid is no wall")
    func gridIsIgnored() {
        var bitmap = MapRoomDetectorTests.twoRoomDungeon()
        for x in stride(from: 75, to: 550, by: 25) { bitmap.fill(x: x, y: 54, width: 1, height: 292, with: 245) }
        for y in stride(from: 75, to: 350, by: 25) { bitmap.fill(x: 54, y: y, width: 492, height: 1, with: 245) }
        let detection = MapRoomDetector.detectWalls(bitmap: bitmap)

        // A grid line inside the left room.
        #expect(value(detection, 100, 200) == MapWallDetection.free)
        #expect(value(detection, 150, 125) == MapWallDetection.free)
    }

    @Test("Light walls on a dark floor are marked as well")
    func invertedPicture() {
        let normal = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon())
        let inverted = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon(invert: true))

        #expect(inverted.wallPixelCount == normal.wallPixelCount)
        #expect(value(inverted, 300, 100) == MapWallDetection.wall)
    }

    @Test("The overlay is as large as the analysed picture")
    func overlayHasTheSizeOfThePicture() throws {
        let detection = MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon())

        let overlay = try #require(detection.overlay)
        #expect(overlay.width == 600)
        #expect(overlay.height == 400)
    }

    @Test("A picture without walls has no result")
    func blankPicture() {
        let detection = MapRoomDetector.detectWalls(bitmap: MapGrayBitmap(width: 300, height: 200))

        #expect(detection.isEmpty)
        #expect(detection.overlay == nil)
    }
}

@MainActor
@Suite("Wall detection in the editor", .serialized)
struct MapWallDetectionEditorTests {
    @Test("The model goes from analysing to the result and back to idle")
    func modelPhases() {
        let model = MapWallDetectionModel()
        #expect(model.phase == .idle)
        #expect(!model.isVisible)

        model.begin()
        #expect(model.isAnalyzing)
        #expect(model.isVisible)

        model.show(MapRoomDetector.detectWalls(bitmap: MapRoomDetectorTests.twoRoomDungeon()))
        #expect(model.phase == .result)
        #expect(!model.isAnalyzing)
        #expect(model.detection.overlay != nil)

        model.reset()
        #expect(model.phase == .idle)
        #expect(model.detection.isEmpty)
    }

    @Test("A map without a usable picture reports that no walls were found")
    func noPictureFails() {
        let map = MapModel(
            id: UUID(),
            name: "Wall Test Map",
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
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        #expect(session.canDetectWalls)

        controller.startWallDetection(editorModel: session)

        #expect(session.wallDetection.phase == .failed)
        #expect(session.canDetectWalls)
        controller.dismissWallDetection(editorModel: session)
        #expect(session.wallDetection.phase == .idle)
    }

    @Test("No wall detection in the player display mode or the tile editor")
    func gatedByTheEditorMode() {
        let map = MapModel(
            id: UUID(),
            name: "Wall Test Map",
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 400,
            height: 200,
            mapPins: []
        )
        let player = MapEditorSession(
            map: map, image: AKImage(), photoDegrees: 0, containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .player)
        )
        let tile = MapEditorSession(
            map: map, image: AKImage(), photoDegrees: 0, containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master, isTileEditor: true)
        )

        #expect(!player.canDetectWalls)
        #expect(!tile.canDetectWalls)
    }
}
#endif
