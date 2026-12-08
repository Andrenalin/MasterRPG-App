// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("Room detection: finding rooms in a map picture")
struct MapRoomDetectorTests {
    private static let wall: UInt8 = 0
    private static let floor: UInt8 = 255

    /// A dungeon of two rooms side by side on a white background: outer walls from (50, 50) to
    /// (550, 350), 4 pixels thick, and a divider at x = 298 with a doorway 12 pixels high.
    static func twoRoomDungeon(
        dividerGap: Bool = true,
        invert: Bool = false,
        grid: Bool = false,
        speck: Bool = false
    ) -> MapGrayBitmap {
        var bitmap = MapGrayBitmap(width: 600, height: 400, fill: floor)
        if grid {
            for x in stride(from: 75, to: 550, by: 25) { bitmap.fill(x: x, y: 54, width: 1, height: 292, with: wall) }
            for y in stride(from: 75, to: 350, by: 25) { bitmap.fill(x: 54, y: y, width: 492, height: 1, with: wall) }
        }
        bitmap.fill(x: 50, y: 50, width: 504, height: 4, with: wall)
        bitmap.fill(x: 50, y: 346, width: 504, height: 4, with: wall)
        bitmap.fill(x: 50, y: 50, width: 4, height: 300, with: wall)
        bitmap.fill(x: 550, y: 50, width: 4, height: 300, with: wall)
        if dividerGap {
            bitmap.fill(x: 298, y: 50, width: 4, height: 140, with: wall)
            bitmap.fill(x: 298, y: 202, width: 4, height: 148, with: wall)
        } else {
            bitmap.fill(x: 298, y: 50, width: 4, height: 300, with: wall)
        }
        if speck {
            // A closed 10 x 10 cell: too small to be a room.
            bitmap.fill(x: 100, y: 100, width: 10, height: 10, with: wall)
            bitmap.fill(x: 102, y: 102, width: 6, height: 6, with: floor)
        }
        if invert {
            bitmap.pixels = bitmap.pixels.map { 255 - $0 }
        }
        return bitmap
    }

    private let canvas = CGSize(width: 600, height: 400)

    @Test("Two rooms with a doorway between them are two candidates, left first")
    func findsBothRooms() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)

        #expect(analysis.candidates.count == 2)
        let left = try #require(analysis.candidates.first?.polygon.bounds)
        let right = try #require(analysis.candidates.last?.polygon.bounds)
        #expect(left.midX < right.midX)
        #expect(abs(left.minX - 54) < 8)
        #expect(abs(left.maxX - 298) < 8)
        #expect(abs(right.minX - 302) < 8)
        #expect(abs(right.maxX - 546) < 8)
        #expect(abs(left.minY - 54) < 8)
        #expect(abs(left.maxY - 346) < 8)
    }

    @Test("A room outline has few pins")
    func outlineHasFewVertices() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)

        for candidate in analysis.candidates {
            #expect((4...MapRoomDetector.maximumVertices).contains(candidate.polygon.count))
        }
        let first = try #require(analysis.candidates.first)
        #expect(first.polygon.count <= 6)
    }

    @Test("The doorway is a door on both rooms, along the divider")
    func findsTheDoor() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)

        for candidate in analysis.candidates {
            let door = try #require(candidate.doors.first)
            #expect(candidate.doors.count == 1)
            #expect(abs(door.start.x - 300) < 4)
            #expect(abs(door.end.x - 300) < 4)
            #expect(min(door.start.y, door.end.y) > 185)
            #expect(max(door.start.y, door.end.y) < 207)
        }
        #expect(analysis.candidates.first?.doors == analysis.candidates.last?.doors)
    }

    @Test("Without a doorway there is no door")
    func closedDividerHasNoDoor() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(dividerGap: false), canvasSize: canvas)

        #expect(analysis.candidates.count == 2)
        #expect(analysis.candidates.allSatisfy { $0.doors.isEmpty })
    }

    @Test("The surroundings of the dungeon are no room")
    func outsideIsNoRoom() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)

        for candidate in analysis.candidates {
            let bounds = candidate.polygon.bounds ?? .zero
            #expect(bounds.minX > 40 && bounds.maxX < 560 && bounds.minY > 40 && bounds.maxY < 360)
        }
    }

    @Test("A drawn grid does not split the rooms")
    func gridLinesAreNoWalls() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(grid: true), canvasSize: canvas)

        #expect(analysis.candidates.count == 2)
    }

    @Test("A tiny closed cell is noise, not a room")
    func tinyCellIsIgnored() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(speck: true), canvasSize: canvas)

        #expect(analysis.candidates.count == 2)
    }

    @Test("Light walls on a dark floor are found as well")
    func invertedPolarity() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(invert: true), canvasSize: canvas)

        #expect(analysis.candidates.count == 2)
    }

    @Test("A picture without walls has no rooms")
    func blankPicture() {
        let blank = MapGrayBitmap(width: 300, height: 200, fill: 255)

        #expect(MapRoomDetector.analyze(bitmap: blank, canvasSize: CGSize(width: 300, height: 200)).candidates.isEmpty)
    }

    @Test("The result is in the coordinates of the canvas, not of the bitmap")
    func scalesToTheCanvas() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: CGSize(width: 1200, height: 800))

        let left = try #require(analysis.candidates.first?.polygon.bounds)
        #expect(abs(left.minX - 108) < 16)
        #expect(abs(left.maxX - 596) < 16)
        #expect(abs(left.maxY - 692) < 16)
    }

    @Test("The area is reported in canvas units")
    func areaInCanvasUnits() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: CGSize(width: 1200, height: 800))

        let area = try #require(analysis.candidates.first?.area)
        // About 244 x 292 bitmap pixels, each worth 2 x 2 canvas units.
        #expect(abs(area - 244 * 292 * 4) < 244 * 292 * 4 * 0.1)
    }

    // MARK: - Existing rooms

    @Test("A room that already exists is not suggested again")
    func existingRoomIsExcluded() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)
        let leftBounds = try #require(analysis.candidates.first?.polygon.bounds)
        let existing = MapEntryModel(
            id: UUID(), name: "Left", content: "",
            coordinates: [
                CGPoint(x: leftBounds.minX, y: leftBounds.minY), CGPoint(x: leftBounds.maxX, y: leftBounds.minY),
                CGPoint(x: leftBounds.maxX, y: leftBounds.maxY), CGPoint(x: leftBounds.minX, y: leftBounds.maxY)
            ]
        )

        let remaining = analysis.remaining(excluding: [existing], skipped: [])

        #expect(remaining.count == 1)
        #expect((remaining.first?.polygon.bounds?.midX ?? 0) > 300)
    }

    @Test("A hex grid covers the whole map but hides no room")
    func hexGridIsNoRoom() {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)
        let grid = MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 600, y: 0), CGPoint(x: 600, y: 400), CGPoint(x: 0, y: 400)],
            isHexGrid: true
        )

        #expect(analysis.remaining(excluding: [grid], skipped: []).count == 2)
    }

    @Test("A skipped candidate is left out")
    func skippedIsExcluded() throws {
        let analysis = MapRoomDetector.analyze(bitmap: Self.twoRoomDungeon(), canvasSize: canvas)
        let first = try #require(analysis.candidates.first)

        let remaining = analysis.remaining(excluding: [], skipped: [first.id])

        #expect(remaining.count == 1)
        #expect(remaining.first?.id != first.id)
    }

    // MARK: - Segments

    @Test("Two rooms detect a shared wall as one: the segment matches in either direction")
    func duplicateSegments() {
        let a = MapDetectedSegment(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 0))
        let reversed = MapDetectedSegment(start: CGPoint(x: 101, y: 1), end: CGPoint(x: -1, y: 0))
        let other = MapDetectedSegment(start: CGPoint(x: 0, y: 50), end: CGPoint(x: 100, y: 50))

        #expect(a.isDuplicate(of: reversed, tolerance: 3))
        #expect(!a.isDuplicate(of: other, tolerance: 3))
    }

    // MARK: - Rasterizing

    /// 100 x 50, white with a black 20 x 10 block in the top-left corner.
    private func markedImage() throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 100, height: 50, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        context.setFillColor(gray: 0, alpha: 1)
        // CGContext rows start at the bottom.
        context.fill(CGRect(x: 0, y: 40, width: 20, height: 10))
        return try #require(context.makeImage())
    }

    private func pixel(_ bitmap: MapGrayBitmap, fractionX: Double, fractionY: Double) -> UInt8 {
        let x = min(bitmap.width - 1, Int(Double(bitmap.width) * fractionX))
        let y = min(bitmap.height - 1, Int(Double(bitmap.height) * fractionY))
        return bitmap.pixels[y * bitmap.width + x]
    }

    @Test("An unrotated photo keeps its top-left corner at the top left")
    func rasterizeUnrotated() throws {
        let bitmap = try #require(MapRoomDetector.rasterize(try markedImage(), degrees: 0, canvasSize: CGSize(width: 100, height: 50)))

        #expect(max(bitmap.width, bitmap.height) == MapRoomDetector.maximumAnalysisPixels)
        #expect(pixel(bitmap, fractionX: 0.05, fractionY: 0.05) < 64)
        #expect(pixel(bitmap, fractionX: 0.95, fractionY: 0.05) > 192)
        #expect(pixel(bitmap, fractionX: 0.05, fractionY: 0.95) > 192)
    }

    @Test("A photo rotated by 90 degrees clockwise moves its top-left corner to the top right")
    func rasterizeRotated() throws {
        let bitmap = try #require(MapRoomDetector.rasterize(try markedImage(), degrees: 90, canvasSize: CGSize(width: 50, height: 100)))

        #expect(pixel(bitmap, fractionX: 0.95, fractionY: 0.03) < 64)
        #expect(pixel(bitmap, fractionX: 0.05, fractionY: 0.03) > 192)
        #expect(pixel(bitmap, fractionX: 0.95, fractionY: 0.95) > 192)
    }

    @Test("The result of an analysed image is in canvas coordinates")
    func analyzeImageEndToEnd() async throws {
        let size = CGSize(width: 600, height: 400)
        let dungeon = Self.twoRoomDungeon()
        let provider = try #require(CGDataProvider(data: Data(dungeon.pixels) as CFData))
        let image = try #require(CGImage(
            width: 600, height: 400, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 600,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ))

        let analysis = await MapRoomDetector.analyze(image: image, degrees: 0, canvasSize: size)

        #expect(analysis.candidates.count == 2)
        let left = try #require(analysis.candidates.first?.polygon.bounds)
        #expect(abs(left.minX - 54) < 12)
        #expect(abs(left.maxX - 298) < 12)
    }
}
#endif
