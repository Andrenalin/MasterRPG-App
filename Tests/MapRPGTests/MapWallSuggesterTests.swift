// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@testable import MapRPG

private func akImage(_ image: CGImage) -> AKImage {
#if os(macOS)
    AKImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
#else
    AKImage(cgImage: image)
#endif
}

/// A map picture drawn from rectangles: a light floor with walls in some colour on it.
private struct WallPicture {
    var width = 320
    var height = 240
    var floor: (UInt8, UInt8, UInt8) = (205, 200, 185)
    var rectangles: [(rect: CGRect, color: (UInt8, UInt8, UInt8))] = []
    /// Draws every wall in a brick-like grain: dark mortar lines in a regular grid.
    var brick: Set<Int> = []
    /// How far a channel of a pixel may stray from its colour, as the same deterministic pattern every time.
    var noise = 0

    /// The colour of the pixel at `(x, y)`: the last rectangle that holds it, else the floor.
    func color(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
        var color = floor
        for (index, entry) in rectangles.enumerated().reversed() where entry.rect.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) {
            color = brick.contains(index) && (x % 6 == 0 || y % 4 == 0)
                ? (entry.color.0 / 2, entry.color.1 / 2, entry.color.2 / 2)
                : entry.color
            break
        }
        guard noise > 0 else { return color }
        func strayed(_ value: UInt8, _ salt: Int) -> UInt8 {
            let hash = (x &* 73_856_093) ^ (y &* 19_349_663) ^ (salt &* 83_492_791)
            let offset = Int(UInt(bitPattern: hash) % UInt(2 * noise + 1)) - noise
            return UInt8(max(0, min(255, Int(value) + offset)))
        }
        return (strayed(color.0, 1), strayed(color.1, 2), strayed(color.2, 3))
    }

    var bitmap: MapWallBitmap {
        MapWallBitmap(width: width, height: height) { x, y in color(x, y) }
    }

    var cgImage: CGImage {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let color = color(x, y)
                let offset = (y * width + x) * 4
                rgba[offset] = color.0
                rgba[offset + 1] = color.1
                rgba[offset + 2] = color.2
            }
        }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
    }
}

private let stone: (UInt8, UInt8, UInt8) = (70, 55, 45)

private func rectangle(_ rect: CGRect) -> [CGPoint] {
    [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
}

private func center(_ corners: [CGPoint]) -> CGPoint {
    MapWallRaster.centroid(of: corners)
}

/// A U of walls: the left one is drawn, the rest is found. Horizontal at the top from x 20 to 220, down on the right
/// from y 40 to 180, and back at the bottom from x 100 to 228.
private func uShape() -> WallPicture {
    var picture = WallPicture()
    picture.rectangles = [
        (CGRect(x: 20, y: 40, width: 208, height: 8), stone),
        (CGRect(x: 220, y: 40, width: 8, height: 148), stone),
        (CGRect(x: 100, y: 180, width: 128, height: 8), stone)
    ]
    return picture
}

@Suite("Finding walls that look like the one drawn")
struct MapWallSuggesterTests {
    @Test("The walls joined to a drawn wall are found, the nearest first")
    func findsTheConnectedWallsInOrder() {
        let picture = uShape()
        let seed = rectangle(CGRect(x: 20, y: 38, width: 80, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.count >= 3)
        // First the rest of the top wall, then the wall on the right, then the bottom.
        let first = center(found[0].corners)
        #expect(abs(first.y - 44) < 4 && first.x > 100 && first.x < 230)
        #expect(found.contains { abs(center($0.corners).x - 224) < 4 && abs(center($0.corners).y - 110) < 40 })
        #expect(found.contains { abs(center($0.corners).y - 184) < 4 })
        #expect(found.map(\.distance) == found.map(\.distance).sorted())
        // Thick like the drawn wall: about 8 pixels.
        let corners = found[0].corners
        let thickness = min(hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y), hypot(corners[2].x - corners[1].x, corners[2].y - corners[1].y))
        #expect(thickness > 6 && thickness < 11)
    }

    @Test("Thin and thick walls are found alike, with a noisy picture", arguments: [4.0, 6.0, 12.0])
    func wallsOfAnyThickness(thickness: Double) {
        var picture = WallPicture()
        picture.noise = 10
        picture.rectangles = [
            (CGRect(x: 20, y: 40, width: 208, height: thickness), stone),
            (CGRect(x: 228 - thickness, y: 40, width: thickness, height: 148), stone),
            (CGRect(x: 100, y: 188 - thickness, width: 128, height: thickness), stone)
        ]
        let seed = rectangle(CGRect(x: 18, y: 38, width: 82, height: thickness + 4))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.count == 3)
        #expect(found.first.map { abs(center($0.corners).y - (40 + thickness / 2)) < 3 } == true)
    }

    @Test("The drawn wall and the suggestions together leave no hole in the walls, at corners, joints and ends", arguments: [
        (4.0, false), (8.0, false), (14.0, false), (8.0, true)
    ])
    func noHolesAtJoints(thickness: Double, withBranch: Bool) {
        var picture = WallPicture()
        picture.rectangles = [
            (CGRect(x: 20, y: 40, width: 208, height: thickness), stone),
            (CGRect(x: 228 - thickness, y: 40, width: thickness, height: 148), stone),
            (CGRect(x: 100, y: 188 - thickness, width: 128, height: thickness), stone)
        ]
        if withBranch { picture.rectangles.append((CGRect(x: 120, y: 40, width: thickness, height: 100), stone)) }
        let seed = rectangle(CGRect(x: 18, y: 38, width: 82, height: thickness + 4))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        var covered = MapWallRaster.fill(seed, width: picture.width, height: picture.height)
        for wall in found {
            let filled = MapWallRaster.fill(wall.corners, width: picture.width, height: picture.height)
            for index in covered.indices where filled[index] { covered[index] = true }
        }
        var holes = 0
        for y in 0..<picture.height {
            for x in 0..<picture.width where picture.rectangles.contains(where: { $0.rect.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) }) && !covered[y * picture.width + x] {
                holes += 1
            }
        }
        #expect(holes == 0, "uncovered wall pixels")
        // And not much more than the wall: a piece is at most a pixel and a half thicker than the wall.
        #expect(found.allSatisfy { wall in
            let corners = wall.corners
            let thin = min(hypot(corners[1].x - corners[0].x, corners[1].y - corners[0].y), hypot(corners[2].x - corners[1].x, corners[2].y - corners[1].y))
            return thin <= thickness + 2
        })
    }

    @Test("A wall of another colour next to the drawn one is no suggestion")
    func ignoresAnotherColour() {
        var picture = uShape()
        picture.rectangles.append((CGRect(x: 20, y: 48, width: 8, height: 100), (40, 80, 160)))
        let seed = rectangle(CGRect(x: 20, y: 38, width: 80, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        #expect(!found.isEmpty)
        #expect(!found.contains { center($0.corners).x < 40 && center($0.corners).y > 60 })
    }

    @Test("A wide area of the same colour is no wall, and the walls behind it still are found")
    func ignoresThickAreas() {
        var picture = uShape()
        // A block of stone colour, 60 x 60, hanging from the top wall.
        picture.rectangles.append((CGRect(x: 100, y: 48, width: 60, height: 60), stone))
        let seed = rectangle(CGRect(x: 20, y: 38, width: 80, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        // Nothing is made of the block...
        #expect(!found.contains { $0.corners.allSatisfy { $0.y > 60 && $0.y < 106 } && center($0.corners).x < 190 })
        // ...and the wall on the right and the one at the bottom are still found.
        #expect(found.contains { abs(center($0.corners).x - 224) < 5 })
        #expect(found.contains { abs(center($0.corners).y - 184) < 5 })
    }

    @Test("A wall with a brick grain is found by its grain")
    func findsBrickWalls() {
        var picture = uShape()
        picture.brick = [0, 1, 2]
        let seed = rectangle(CGRect(x: 20, y: 38, width: 80, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.count >= 2)
        #expect(found.contains { abs(center($0.corners).x - 224) < 5 })
    }

    @Test("Walls the map has already are not suggested again")
    func skipsCoveredWalls() {
        let picture = uShape()
        let seed = rectangle(CGRect(x: 20, y: 38, width: 80, height: 12))
        let top = rectangle(CGRect(x: 96, y: 38, width: 136, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [top])

        #expect(!found.isEmpty)
        #expect(!found.contains { abs(center($0.corners).y - 44) < 3 && center($0.corners).x > 110 && center($0.corners).x < 215 })
    }

    @Test("When everything is covered, nothing is left to suggest")
    func nothingLeft() {
        var picture = WallPicture()
        picture.rectangles = [(CGRect(x: 20, y: 40, width: 120, height: 8), stone)]
        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: rectangle(CGRect(x: 20, y: 38, width: 120, height: 12)), covered: [])

        #expect(found.isEmpty)
    }

    @Test("A picture without anything like the seed, or a seed too small to tell, gives nothing")
    func nothingToFind() {
        let picture = uShape()

        let onFloor = MapWallSuggester.candidates(in: picture.bitmap, seed: rectangle(CGRect(x: 100, y: 100, width: 40, height: 10)), covered: [])
        let tiny = MapWallSuggester.candidates(in: picture.bitmap, seed: rectangle(CGRect(x: 20, y: 40, width: 2, height: 2)), covered: [])
        let line = MapWallSuggester.candidates(in: picture.bitmap, seed: [CGPoint(x: 1, y: 1), CGPoint(x: 5, y: 5)], covered: [])

        #expect(onFloor.isEmpty)
        #expect(tiny.isEmpty)
        #expect(line.isEmpty)
    }

    @Test("A picture that matches almost everywhere gives nothing")
    func tooCommonPattern() {
        var picture = WallPicture()
        picture.floor = stone
        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: rectangle(CGRect(x: 20, y: 40, width: 80, height: 10)), covered: [])

        #expect(found.isEmpty)
    }

    @Test("The walls of a diagonal line are found along it")
    func diagonalWall() {
        var picture = WallPicture(width: 240, height: 240)
        // A diagonal wall drawn as a staircase of 3 pixel steps.
        for step in 0..<60 {
            picture.rectangles.append((CGRect(x: 20 + step * 3, y: 20 + step * 3, width: 8, height: 8), stone))
        }
        let seed = [CGPoint(x: 16, y: 20), CGPoint(x: 28, y: 16), CGPoint(x: 80, y: 68), CGPoint(x: 68, y: 76)]

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        // One wall, which starts where the drawn one ends and runs to the end of the diagonal at about (203, 203).
        #expect(found.count == 1)
        let corners = found.first?.corners ?? []
        #expect((corners.map(\.x).max() ?? 0) > 195)
        #expect((corners.map(\.x).min() ?? 999) < 80)
        // It runs along the diagonal: the centre lies on x == y.
        #expect(abs(center(corners).x - center(corners).y) < 3)
    }
}

@Suite("The picture's pixels and the canvas")
struct MapWallBitmapSpaceTests {
    @Test("A point goes to the canvas and back, with the picture turned and stretched")
    func roundTrip() {
        for degrees in [0.0, 90, 180, 270, 37] {
            let space = MapWallBitmapSpace(
                canvasSize: CGSize(width: 800, height: 400),
                imageSize: CGSize(width: 1000, height: 500),
                degrees: degrees,
                bitmapSize: CGSize(width: 500, height: 250)
            )
            #expect(space.isValid)
            let point = CGPoint(x: 120, y: 80)
            let there = space.bitmapPoint(fromCanvas: point)
            let back = space.canvasPoint(fromBitmap: there)
            #expect(abs(back.x - point.x) < 0.001 && abs(back.y - point.y) < 0.001, "degrees \(degrees)")
        }
    }

    @Test("With no turn the bitmap is the canvas scaled")
    func noTurn() {
        let space = MapWallBitmapSpace(
            canvasSize: CGSize(width: 800, height: 400),
            imageSize: CGSize(width: 1000, height: 500),
            degrees: 0,
            bitmapSize: CGSize(width: 400, height: 200)
        )

        let point = space.bitmapPoint(fromCanvas: CGPoint(x: 200, y: 100))

        #expect(abs(point.x - 100) < 0.001 && abs(point.y - 50) < 0.001)
    }

    @Test("A picture turned a quarter lands the top-left of the picture at the canvas' top-right")
    func quarterTurn() {
        // The picture is 1000 x 500; turned 90 degrees clockwise it is 500 x 1000, drawn at 250 x 500.
        let space = MapWallBitmapSpace(
            canvasSize: CGSize(width: 250, height: 500),
            imageSize: CGSize(width: 1000, height: 500),
            degrees: 90,
            bitmapSize: CGSize(width: 1000, height: 500)
        )

        let corner = space.bitmapPoint(fromCanvas: CGPoint(x: 250, y: 0))

        #expect(abs(corner.x) < 0.001 && abs(corner.y) < 0.001)
    }
}

@MainActor
@Suite("The walls the editor suggests for +")
struct MapWallSuggestionModelTests {
    private func input(_ picture: WallPicture) -> MapWallSearchInput {
        MapWallSearchInput(
            image: picture.cgImage,
            canvasSize: CGSize(width: picture.width, height: picture.height),
            imageSize: CGSize(width: picture.width, height: picture.height),
            degrees: 0
        )
    }

    @Test("The search reads the picture and gives the walls in canvas coordinates")
    func searchesThePicture() async {
        let picture = uShape()
        let request = MapWallSuggestionRequest(seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])
        let model = MapWallSuggestionModel()

        let outline = await model.suggestion(for: request, input: input(picture))

        let found = try? #require(outline)
        #expect(found?.count == 4)
        if let found {
            #expect(abs(center(found).y - 44) < 4)
        }
    }

    @Test("A suggestion that was added is not offered again, and one that was deleted does not come back")
    func adoptAndReject() async throws {
        let picture = uShape()
        let request = MapWallSuggestionRequest(seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])
        let model = MapWallSuggestionModel()
        let first = try #require(await model.suggestion(for: request, input: input(picture)))

        let entryId = UUID()
        model.adopt(first, as: entryId)
        let second = model.next
        #expect(second != nil && second != first)

        // The user deletes the added wall: a new search finds it again, but it is left out.
        model.noteDeleted(entryId)
        model.search(nil, input: nil)
        let again = await model.suggestion(for: request, input: input(picture))
        #expect(again != nil)
        #expect(again != first)
    }

    @Test("Deleting a wall that was not suggested rejects nothing")
    func deleteOfOtherEntry() async throws {
        let picture = uShape()
        let request = MapWallSuggestionRequest(seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])
        let model = MapWallSuggestionModel()
        let first = try #require(await model.suggestion(for: request, input: input(picture)))

        model.noteDeleted(UUID())

        #expect(model.next == first)
    }

    @Test("A request without a picture clears the suggestions")
    func clears() async throws {
        let picture = uShape()
        let request = MapWallSuggestionRequest(seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])
        let model = MapWallSuggestionModel()
        _ = await model.suggestion(for: request, input: input(picture))

        model.search(nil, input: nil)

        #expect(model.next == nil)
    }
}

@MainActor
@Suite("+ adds the next wall of the picture", .serialized)
struct MapWallSuggestionEditorTests {
    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let map: MapModel
    }

    private func makeContext(picture: WallPicture?) -> Context {
        let width = picture?.width ?? 320, height = picture?.height ?? 240
        let map = MapModel(
            id: UUID(),
            name: "Wall Search Map",
            entries: [],
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: Double(width),
            height: Double(height),
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let image = picture.map { akImage($0.cgImage) } ?? AKImage()
        let session = MapEditorSession(
            map: map,
            image: image,
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 400),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        return Context(controller: controller, session: session, map: map)
    }

    /// Draws the left part of the top wall of `uShape()`, with the needles of a sloppy outline.
    private func drawFirstWall(_ context: Context) throws -> UUID {
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let id = try #require(context.controller.addEntry(editorModel: context.session))
        // The outline in map coordinates: a tap is converted through the viewport, which the test does not fix.
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), editorModel: context.session))
        return id
    }

    @Test("The request is the wall being drawn, and the other walls, doors and windows are what is covered")
    func request() throws {
        let context = makeContext(picture: uShape())
        #expect(context.controller.wallSuggestionRequest(editorModel: context.session) == nil, "no wall has a shape yet")
        let first = try drawFirstWall(context)

        let request = try #require(context.controller.wallSuggestionRequest(editorModel: context.session))
        #expect(request.seed == rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)))
        #expect(request.covered.isEmpty)

        context.controller.changeDrawingType(.door, editorModel: context.session)
        #expect(context.controller.wallSuggestionRequest(editorModel: context.session) == nil, "only walls are searched")
        _ = first
    }

    @Test("+ adds a wall with the outline of the next wall in the picture, and again the one after it")
    func plusTakesTheSuggestion() async throws {
        let context = makeContext(picture: uShape())
        let first = try drawFirstWall(context)

        let second = try #require(await context.controller.addNextEntry(editorModel: context.session))
        let secondWall = try #require(context.session.workingCopy?.entries.first { $0.id == second })
        #expect(second != first)
        #expect(secondWall.roomType == .wall)
        #expect(secondWall.coordinates.count == 4)
        #expect(abs(center(secondWall.coordinates).y - 44) < 4, "the rest of the top wall")
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == second)
        #expect(context.session.editEntries.entries.first?.coordinates == secondWall.coordinates)

        let third = try #require(await context.controller.addNextEntry(editorModel: context.session))
        let thirdWall = try #require(context.session.workingCopy?.entries.first { $0.id == third })
        #expect(thirdWall.coordinates.count == 4)
        #expect(abs(center(thirdWall.coordinates).x - 224) < 5, "then the wall on the right")
    }

    @Test("A suggested wall that is deleted is not suggested again")
    func deletedSuggestionStaysAway() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        let second = try #require(await context.controller.addNextEntry(editorModel: context.session))
        let suggested = try #require(context.session.workingCopy?.entries.first { $0.id == second }?.coordinates)

        #expect(context.controller.deleteStructure(entryId: second, editorModel: context.session))
        // The first wall is the one being edited again, as in the editor after a delete.
        context.controller.beginEditingEntry(try #require(context.session.workingCopy?.entries.first?.id), editorModel: context.session)
        let next = try #require(await context.controller.addNextEntry(editorModel: context.session))
        let nextOutline = try #require(context.session.workingCopy?.entries.first { $0.id == next }?.coordinates)

        #expect(nextOutline != suggested)
        #expect(abs(center(nextOutline).y - 44) > 10, "not the top wall again")
    }

    @Test("Without a picture to read, + adds an empty wall like before")
    func emptyWithoutPicture() async throws {
        let context = makeContext(picture: nil)
        _ = try drawFirstWall(context)

        let second = try #require(await context.controller.addNextEntry(editorModel: context.session))

        #expect(context.session.workingCopy?.entries.first { $0.id == second }?.coordinates.isEmpty == true)
    }

    @Test("Rooms and doors get an empty entry from +, and nothing is searched")
    func roomsStayEmpty() async throws {
        let context = makeContext(picture: uShape())
        let room = try #require(await context.controller.addNextEntry(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.coordinates.isEmpty == true)
        #expect(context.session.wallSuggestions.next == nil)

        context.controller.changeDrawingType(.door, editorModel: context.session)
        let door = try #require(await context.controller.addNextEntry(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == door }?.coordinates.isEmpty == true)
    }

    @Test("A wall already drawn on the suggestion is not suggested twice")
    func coveredByAdded() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)

        var seen: [[CGPoint]] = []
        for _ in 0..<3 {
            let id = try #require(await context.controller.addNextEntry(editorModel: context.session))
            if let outline = context.session.workingCopy?.entries.first(where: { $0.id == id })?.coordinates, !outline.isEmpty {
                seen.append(outline)
            }
        }

        #expect(seen.count == 3)
        #expect(Set(seen.map { center($0).x.rounded() * 1000 + center($0).y.rounded() }).count == 3, "three different walls")
    }
}
#endif
