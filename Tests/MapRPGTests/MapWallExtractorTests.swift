// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Wall extraction: walls as polygons")
struct MapWallExtractorTests {
    private static let width = 400
    private static let height = 300

    /// A room in a light surrounding: dark walls 6 pixels thick from (60, 60) to (340, 240), with a
    /// doorway of 40 pixels in the top wall around x = 200 and a divider in the middle.
    private static func roomBitmap(thickness: Int = 6) -> MapGrayBitmap {
        var bitmap = MapGrayBitmap(width: width, height: height, fill: 230)
        let dark: UInt8 = 40
        bitmap.fill(x: 60, y: 60, width: 140 - 20, height: thickness, with: dark)
        bitmap.fill(x: 220, y: 60, width: 340 - 220 + thickness, height: thickness, with: dark)
        bitmap.fill(x: 60, y: 240, width: 280 + thickness, height: thickness, with: dark)
        bitmap.fill(x: 60, y: 60, width: thickness, height: 180 + thickness, with: dark)
        bitmap.fill(x: 340, y: 60, width: thickness, height: 180 + thickness, with: dark)
        bitmap.fill(x: 197, y: 150, width: thickness, height: 96, with: dark)
        return bitmap
    }

    /// The pixels the polygons cover.
    private static func covered(by polygons: [[CGPoint]]) -> [Bool] {
        let grid = MapRoomGrid(canvasSize: CGSize(width: width, height: height))
        _ = grid
        var cells = [UInt8](repeating: 0, count: width * height)
        cells.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.setShouldAntialias(false)
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(gray: 1, alpha: 1)
            for polygon in polygons {
                context.addLines(between: polygon)
                context.closePath()
            }
            context.fillPath()
        }
        return cells.map { $0 > 127 }
    }

    @Test("The walls of a room come out as polygons along the walls, none in the doorway or the middle of a room")
    func roomWalls() throws {
        let detection = MapWallExtractor.extract(bitmap: Self.roomBitmap())
        let covered = Self.covered(by: detection.polygons)

        #expect(!detection.polygons.isEmpty)
        // On the walls.
        #expect(covered[63 * Self.width + 100])
        #expect(covered[243 * Self.width + 200])
        #expect(covered[150 * Self.width + 63])
        #expect(covered[150 * Self.width + 343])
        // The doorway stays open, so does the floor.
        #expect(!covered[63 * Self.width + 200])
        #expect(!covered[100 * Self.width + 120])
        #expect(!covered[200 * Self.width + 280])
        #expect(!covered[20 * Self.width + 20])
    }

    @Test("Every polygon is a simple ring of at least three corners inside the picture")
    func polygonsAreValid() throws {
        let detection = MapWallExtractor.extract(bitmap: Self.roomBitmap())
        let bounds = CGRect(x: 0, y: 0, width: Self.width, height: Self.height).insetBy(dx: -1, dy: -1)

        #expect(detection.polygons.count <= MapWallVectorizer.maximumPolygons)
        for polygon in detection.polygons {
            #expect(polygon.count >= 3)
            #expect(polygon.allSatisfy { bounds.contains($0) })
            #expect(Self.isSimple(polygon))
        }
    }

    @Test("The polygons are in the map's coordinates, not the picture's")
    func usesContentCoordinates() throws {
        let small = MapWallExtractor.extract(bitmap: Self.roomBitmap())
        let large = MapWallExtractor.extract(bitmap: Self.roomBitmap(), canvasSize: CGSize(width: Self.width * 3, height: Self.height * 3))
        let smallBounds = try #require(small.polygons.flatMap { $0 }.bounds)
        let largeBounds = try #require(large.polygons.flatMap { $0 }.bounds)

        #expect(small.polygons.count == large.polygons.count)
        #expect(abs(largeBounds.maxX - smallBounds.maxX * 3) < 1)
        #expect(abs(largeBounds.maxY - smallBounds.maxY * 3) < 1)
    }

    @Test("The lines of a grid across the picture are no walls")
    func gridIsNoWall() {
        // At the size the detector analyses real maps in.
        let width = 1400
        let height = 1000
        var bitmap = MapGrayBitmap(width: width, height: height, fill: 200)
        for x in stride(from: 0, to: width, by: 50) { bitmap.fill(x: x, y: 0, width: 1, height: height, with: 120) }
        for y in stride(from: 0, to: height, by: 50) { bitmap.fill(x: 0, y: y, width: width, height: 1, with: 120) }

        let detection = MapWallExtractor.extract(bitmap: bitmap)

        #expect(detection.polygons.isEmpty)
    }

    @Test("A plain picture has no walls")
    func plainPicture() {
        #expect(MapWallExtractor.extract(bitmap: MapGrayBitmap(width: Self.width, height: Self.height, fill: 180)).polygons.isEmpty)
    }

    @Test("The same picture gives the same polygons")
    func stable() {
        let first = MapWallExtractor.extract(bitmap: Self.roomBitmap())
        let second = MapWallExtractor.extract(bitmap: Self.roomBitmap())

        #expect(first.polygons == second.polygons)
    }

    @Test("A skeleton of a diagonal wall gives rectangles along it")
    func diagonalWall() throws {
        var bitmap = MapGrayBitmap(width: Self.width, height: Self.height, fill: 230)
        for step in 0..<220 {
            bitmap.fill(x: 60 + step, y: 40 + step, width: 6, height: 6, with: 40)
        }
        let detection = MapWallExtractor.extract(bitmap: bitmap)
        let covered = Self.covered(by: detection.polygons)

        #expect(!detection.polygons.isEmpty)
        #expect(covered[(40 + 100) * Self.width + 60 + 100])
        #expect(!covered[(40 + 100) * Self.width + 60 + 160])
    }

    @Test("A piece of the skeleton's path is simplified within its tolerance")
    func simplificationKeepsCorners() {
        let points = (0...20).map { CGPoint(x: CGFloat($0) * 5, y: 0) } + (1...20).map { CGPoint(x: 100, y: CGFloat($0) * 5) }
        let kept = MapWallVectorizer.simplified(points, tolerance: 1.5)

        #expect(kept == [0, 20, 40])
    }

    @Test("A wall is thinned to one pixel and keeps its length")
    func thinningKeepsLength() {
        let width = 40
        let height = 20
        var grid = [UInt8](repeating: 0, count: (width + 2) * (height + 2))
        for y in 7...12 {
            for x in 5...34 { grid[(y + 1) * (width + 2) + x + 1] = 1 }
        }
        MapWallVectorizer.thin(&grid, width: width + 2, height: height + 2)

        let remaining = grid.indices.filter { grid[$0] != 0 }
        let columns = Set(remaining.map { $0 % (width + 2) })
        #expect(remaining.count < 45)
        #expect(columns.count >= 24)
    }

    /// No two edges that are not neighbours cross.
    private static func isSimple(_ polygon: [CGPoint]) -> Bool {
        let count = polygon.count
        for first in 0..<count {
            for second in first + 1..<count {
                if second == first + 1 || (first == 0 && second == count - 1) { continue }
                if segmentsCross(
                    polygon[first], polygon[(first + 1) % count],
                    polygon[second], polygon[(second + 1) % count]
                ) { return false }
            }
        }
        return true
    }

    private static func segmentsCross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func cross(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }
}

@MainActor
@Suite("Saving the detected walls in the editor", .serialized)
struct MapWallSaveEditorTests {
    private func makeSession() -> (MapEditController, MapEditorSession, MapModel) {
        let map = MapModel(
            id: UUID(),
            name: "Wall Save Test Map",
            entries: [MapEntryModel.fixture(name: "Hall", coordinates: [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 90)])],
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 400,
            height: 200,
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master, isTileEditor: false)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        return (controller, session, map)
    }

    private static func detection(polygonCount: Int) -> MapWallDetection {
        var detection = MapWallDetection.empty
        detection.polygons = (0..<polygonCount).map { index in
            let y = CGFloat(20 + index * 10)
            return [CGPoint(x: 20, y: y), CGPoint(x: 300, y: y), CGPoint(x: 300, y: y + 4), CGPoint(x: 20, y: y + 4)]
        }
        return detection
    }

    @Test("Saving puts the polygons next to the room as hidden wall entries, and a second save replaces them")
    func saveAndReplace() throws {
        let (controller, session, _) = makeSession()
        let copy = try #require(session.workingCopy)
        #expect(copy.entries.count == 1)

        session.wallDetection.show(Self.detection(polygonCount: 3))
        controller.saveDetectedWalls(editorModel: session)

        #expect(copy.entries.count == 4)
        #expect(copy.entries.count(where: \.isWall) == 3)
        #expect(copy.entries.count(where: \.isRoom) == 1)
        #expect(copy.entries.first?.name == "Hall", "the rooms keep their place")
        #expect(copy.entries.filter(\.isWall).allSatisfy { !$0.isShown && $0.isGroupHidden && $0.coordinates.count == 4 })
        #expect(!session.wallDetection.isVisible, "the bar closes after saving")
        #expect(controller.savedWallCount(editorModel: session) == 3)

        session.wallDetection.show(Self.detection(polygonCount: 2))
        controller.saveDetectedWalls(editorModel: session)

        #expect(copy.entries.count(where: \.isWall) == 2)
        #expect(copy.entries.count(where: \.isRoom) == 1)
    }

    @Test("The editor's canvas never shows a saved wall as a room")
    func canvasSkipsWalls() throws {
        let (controller, session, _) = makeSession()

        session.wallDetection.show(Self.detection(polygonCount: 3))
        controller.saveDetectedWalls(editorModel: session)

        #expect(session.entries.entries.allSatisfy { !$0.isWall })
    }

    @Test("Undo takes the saved walls back in one step, redo puts them again")
    func undoAndRedo() throws {
        let (controller, session, _) = makeSession()
        let copy = try #require(session.workingCopy)

        session.wallDetection.show(Self.detection(polygonCount: 3))
        controller.saveDetectedWalls(editorModel: session)
        #expect(copy.entries.count(where: \.isWall) == 3)

        #expect(controller.undo(editorModel: session))
        let restored = try #require(session.workingCopy)
        #expect(restored.entries.count(where: \.isWall) == 0)
        #expect(restored.entries.count(where: \.isRoom) == 1)

        #expect(controller.redo(editorModel: session))
        #expect(try #require(session.workingCopy).entries.count(where: \.isWall) == 3)
    }

    @Test("Removing the saved walls leaves the rooms, and is one undo step")
    func remove() throws {
        let (controller, session, _) = makeSession()
        session.wallDetection.show(Self.detection(polygonCount: 2))
        controller.saveDetectedWalls(editorModel: session)

        controller.removeSavedWalls(editorModel: session)
        let copy = try #require(session.workingCopy)
        #expect(copy.entries.count(where: \.isWall) == 0)
        #expect(copy.entries.count(where: \.isRoom) == 1)

        #expect(controller.undo(editorModel: session))
        #expect(try #require(session.workingCopy).entries.count(where: \.isWall) == 2)
    }

    @Test("Nothing is saved without polygons or outside the result")
    func guards() throws {
        let (controller, session, _) = makeSession()
        let copy = try #require(session.workingCopy)

        controller.saveDetectedWalls(editorModel: session)
        #expect(copy.entries.count == 1)

        session.wallDetection.show(Self.detection(polygonCount: 0))
        controller.saveDetectedWalls(editorModel: session)
        #expect(copy.entries.count == 1)

        controller.removeSavedWalls(editorModel: session)
        #expect(copy.entries.count == 1)
    }
}
#endif
