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

    /// For every pixel the index of the last rectangle that holds it, -1 for none. Each rectangle is painted once, so a
    /// picture with hundreds of them is not slow to draw in a Debug build.
    func owners() -> [Int] {
        var owners = [Int](repeating: -1, count: width * height)
        for (index, entry) in rectangles.enumerated() {
            let first = max(0, Int((entry.rect.minX - 0.5).rounded(.up))), last = min(width - 1, Int((entry.rect.maxX - 0.5).rounded(.up)) - 1)
            let top = max(0, Int((entry.rect.minY - 0.5).rounded(.up))), bottom = min(height - 1, Int((entry.rect.maxY - 0.5).rounded(.up)) - 1)
            guard first <= last, top <= bottom else { continue }
            for y in top...bottom { for x in first...last { owners[y * width + x] = index } }
        }
        return owners
    }

    /// The colour of the pixel at `(x, y)`: the last rectangle that holds it (`owner`, from `owners()`), else the floor.
    func color(_ x: Int, _ y: Int, owner: Int) -> (UInt8, UInt8, UInt8) {
        var color = floor
        if owner >= 0 {
            let entry = rectangles[owner]
            color = brick.contains(owner) && (x % 6 == 0 || y % 4 == 0)
                ? (entry.color.0 / 2, entry.color.1 / 2, entry.color.2 / 2)
                : entry.color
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
        let owners = owners()
        return MapWallBitmap(width: width, height: height) { x, y in color(x, y, owner: owners[y * width + x]) }
    }

    var cgImage: CGImage {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        let owners = owners()
        for y in 0..<height {
            for x in 0..<width {
                let color = color(x, y, owner: owners[y * width + x])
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

    @Test("A wall behind a gap, where a door breaks the wall, is found in the same scan, after the walls that touch the drawn one")
    func wallBehindAGap() {
        var picture = WallPicture()
        picture.rectangles = [
            (CGRect(x: 20, y: 40, width: 100, height: 8), stone),
            (CGRect(x: 150, y: 40, width: 100, height: 8), stone)
        ]
        let seed = rectangle(CGRect(x: 20, y: 38, width: 40, height: 12))

        let found = MapWallSuggester.candidates(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.count >= 2)
        #expect(found.first.map { center($0.corners).x < 120 } == true, "the rest of the drawn wall comes first")
        #expect(found.last.map { center($0.corners).x > 150 } == true, "the wall behind the gap comes last")
    }

    @Test("The colour and grain come from the pattern seed, not from the outline the walk starts at")
    func patternSeedKeepsThePattern() {
        var picture = WallPicture()
        let blue: (UInt8, UInt8, UInt8) = (60, 100, 150)
        picture.rectangles = [
            (CGRect(x: 20, y: 40, width: 100, height: 8), stone),
            (CGRect(x: 20, y: 120, width: 100, height: 8), blue)
        ]
        let brownSeed = rectangle(CGRect(x: 20, y: 38, width: 40, height: 12))
        let blueStart = rectangle(CGRect(x: 20, y: 118, width: 40, height: 12))

        let keepsPattern = MapWallSuggester.candidates(in: picture.bitmap, seed: blueStart, covered: [], patternSeed: brownSeed)
        let ownPattern = MapWallSuggester.candidates(in: picture.bitmap, seed: blueStart, covered: [])

        #expect(!keepsPattern.isEmpty)
        #expect(keepsPattern.allSatisfy { abs(center($0.corners).y - 44) < 6 }, "only the brown wall is a wall")
        #expect(!ownPattern.isEmpty)
        #expect(ownPattern.allSatisfy { abs(center($0.corners).y - 124) < 6 }, "without it the blue outline gives its own pattern")
    }
}

private let wood: (UInt8, UInt8, UInt8) = (150, 100, 50)
private let glass: (UInt8, UInt8, UInt8) = (120, 170, 225)

/// A wall along the top with three wooden doors and two windows of glass set into it. The first door is drawn.
private func doorsPicture() -> WallPicture {
    var picture = WallPicture()
    picture.rectangles = [(CGRect(x: 20, y: 40, width: 290, height: 8), stone)]
    for x in [60.0, 140, 230] { picture.rectangles.append((CGRect(x: x, y: 40, width: 24, height: 8), wood)) }
    for x in [100.0, 180] { picture.rectangles.append((CGRect(x: x, y: 40, width: 30, height: 8), glass)) }
    return picture
}

private let drawnDoor = rectangle(CGRect(x: 59, y: 38, width: 26, height: 12))

@Suite("Finding doors and windows that look like the one drawn")
struct MapWallOpeningTests {
    private func side(_ corners: [CGPoint], _ index: Int) -> Double {
        hypot(corners[(index + 1) % 4].x - corners[index].x, corners[(index + 1) % 4].y - corners[index].y)
    }

    @Test("The other doors are found, nearest first, as big as the doors, and the windows and the wall are not")
    func findsTheOtherDoors() {
        let found = MapWallSuggester.openings(in: doorsPicture().bitmap, seed: drawnDoor, covered: [])

        #expect(found.count == 2)
        #expect(found.map(\.distance) == found.map(\.distance).sorted())
        let centers = found.map { center($0.corners) }
        #expect(abs(centers[0].x - 152) < 3 && abs(centers[0].y - 44) < 3)
        #expect(abs(centers[1].x - 242) < 3 && abs(centers[1].y - 44) < 3)
        for door in found {
            let sides = [side(door.corners, 0), side(door.corners, 1)].sorted()
            #expect(abs(sides[1] - 24) < 3, "as long as the door")
            #expect(abs(sides[0] - 8) < 3, "as thick as the door")
        }
    }

    @Test("A window finds the other window, not the doors")
    func windowsFindWindows() {
        let seed = rectangle(CGRect(x: 99, y: 38, width: 32, height: 12))

        let found = MapWallSuggester.openings(in: doorsPicture().bitmap, seed: seed, covered: [])

        #expect(found.count == 1)
        #expect(abs(center(found[0].corners).x - 195) < 3)
    }

    @Test("A door the map has already is not found again")
    func coveredDoorsAreLeftOut() {
        let second = rectangle(CGRect(x: 140, y: 40, width: 24, height: 8))

        let found = MapWallSuggester.openings(in: doorsPicture().bitmap, seed: drawnDoor, covered: [second])

        #expect(found.count == 1)
        #expect(abs(center(found[0].corners).x - 242) < 3)
    }

    @Test("A block of the colour that is much bigger than the door is no door")
    func bigBlocksAreNoDoors() {
        var picture = doorsPicture()
        picture.rectangles.append((CGRect(x: 150, y: 120, width: 80, height: 50), wood))

        let found = MapWallSuggester.openings(in: picture.bitmap, seed: drawnDoor, covered: [])

        #expect(found.count == 2)
        #expect(found.allSatisfy { center($0.corners).y < 60 })
    }

    @Test("A door drawn on the plain floor tells no pattern, so nothing is found")
    func nothingWithoutAPattern() {
        // The floor is most of the picture, so its colour is no door's.
        let found = MapWallSuggester.openings(in: doorsPicture().bitmap, seed: rectangle(CGRect(x: 100, y: 150, width: 26, height: 12)), covered: [])

        #expect(found.isEmpty)
    }

    @Test("The smallest rectangle round points is found at any angle")
    func minimumRectangle() throws {
        let angle = 30.0 * .pi / 180
        let along = CGPoint(x: cos(angle), y: sin(angle)), across = CGPoint(x: -sin(angle), y: cos(angle))
        var points: [CGPoint] = []
        for u in stride(from: 0.0, through: 20, by: 1) {
            for v in stride(from: 0.0, through: 6, by: 1) {
                points.append(CGPoint(x: 50 + along.x * u + across.x * v, y: 70 + along.y * u + across.y * v))
            }
        }

        let rectangle = try #require(MapWallGeometry.minimumRectangle(of: points))

        #expect(abs(rectangle.length - 20) < 0.01 && abs(rectangle.width - 6) < 0.01)
        #expect(abs(abs(rectangle.direction.x * along.x + rectangle.direction.y * along.y) - 1) < 0.001)
        #expect(abs(rectangle.center.x - (50 + along.x * 10 + across.x * 3)) < 0.01)
        #expect(MapWallGeometry.minimumRectangle(of: []) == nil)
        #expect(MapWallGeometry.minimumRectangle(of: [CGPoint(x: 3, y: 4)])?.length == 0)
    }

    @Test("Pixels are grouped by touching, also at a corner")
    func components() {
        var mask = [Bool](repeating: false, count: 6 * 4)
        for index in [0, 1, 6 + 2, 6 * 3 + 5] { mask[index] = true }

        let groups = MapWallGeometry.components(of: mask, width: 6, height: 4)

        #expect(groups.count == 2)
        #expect(groups[0].sorted() == [0, 1, 8], "the diagonal neighbour belongs to the group")
        #expect(groups[1] == [6 * 3 + 5])
    }
}

/// A building 260 x 160 with walls 8 thick, one wall in the middle, and so two rooms. The walls' middles are at x 24, 144 and
/// 276 and at y 24 and 176.
private func buildingWalls() -> [[CGPoint]] {
    [
        rectangle(CGRect(x: 20, y: 20, width: 260, height: 8)),
        rectangle(CGRect(x: 20, y: 172, width: 260, height: 8)),
        rectangle(CGRect(x: 20, y: 20, width: 8, height: 160)),
        rectangle(CGRect(x: 272, y: 20, width: 8, height: 160)),
        rectangle(CGRect(x: 140, y: 20, width: 8, height: 160))
    ]
}

private func bounds(_ polygon: [CGPoint]) -> CGRect {
    let xs = polygon.map(\.x), ys = polygon.map(\.y)
    return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
}

private let black: (UInt8, UInt8, UInt8) = (20, 15, 10)
private let paleFill: (UInt8, UInt8, UInt8) = (240, 236, 220)

/// A black wall along y 100...112 with two openings, x 80...110 and 180...220, each filled by a pale bar with a dark line along
/// each long side, like a painted door. Another bar of the same look lies in the floor of a room, not in a wall.
private func paintedDoorsPicture() -> WallPicture {
    var picture = WallPicture()
    picture.floor = (150, 140, 130)
    picture.rectangles = [
        (CGRect(x: 20, y: 100, width: 60, height: 12), black),
        (CGRect(x: 110, y: 100, width: 70, height: 12), black),
        (CGRect(x: 220, y: 100, width: 80, height: 12), black)
    ]
    for rect in [CGRect(x: 80, y: 100, width: 30, height: 12), CGRect(x: 180, y: 100, width: 40, height: 12), CGRect(x: 120, y: 170, width: 30, height: 12)] {
        picture.rectangles.append((rect, black))
        picture.rectangles.append((CGRect(x: rect.minX, y: rect.minY + 2, width: rect.width, height: rect.height - 4), paleFill))
    }
    // The lines along the long sides are what is left of the black rectangles above and below the fill.
    return picture
}

@Suite("Finding painted doors, a pale bar between lines in a wall opening")
struct MapWallPaleBarTests {
    private let seed = rectangle(CGRect(x: 80, y: 100, width: 30, height: 12))

    @Test("The other door is found, not the one drawn, and not a bar of the same look in a room")
    func findsTheOtherDoor() throws {
        let picture = paintedDoorsPicture()

        let found = MapWallSuggester.paleOpenings(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.count == 1)
        let door = try #require(found.first)
        #expect(abs(center(door.corners).x - 200) < 4)
        #expect(abs(center(door.corners).y - 106) < 4)
    }

    @Test("A door the map has is not suggested again")
    func coveredDoor() {
        let picture = paintedDoorsPicture()

        let found = MapWallSuggester.paleOpenings(in: picture.bitmap, seed: seed, covered: [rectangle(CGRect(x: 180, y: 100, width: 40, height: 12))])

        #expect(found.isEmpty)
    }

    @Test("An opening without a painted door is no door")
    func openOpening() {
        var picture = paintedDoorsPicture()
        // The second opening, x 180...220, is left bare: the floor shows through.
        picture.rectangles.removeAll { $0.rect.minX == 180 }

        let found = MapWallSuggester.paleOpenings(in: picture.bitmap, seed: seed, covered: [])

        #expect(found.isEmpty)
    }

    @Test("The search for doors finds the painted door, in canvas coordinates")
    func inTheSearch() async {
        let picture = paintedDoorsPicture()
        let request = MapWallSuggestionRequest(kind: .door, seed: seed, covered: [])
        let input = MapWallSearchInput(
            image: picture.cgImage,
            canvasSize: CGSize(width: picture.width, height: picture.height),
            imageSize: CGSize(width: picture.width, height: picture.height),
            degrees: 0
        )

        let found = await MapWallSuggestionSearch.walls(for: request, in: input)

        #expect(found.contains { abs(center($0).x - 200) < 4 && abs(center($0).y - 106) < 4 })
        let doors = found.filter { abs(center($0).x - 200) < 8 && abs(center($0).y - 106) < 8 }
        #expect(doors.count == 1, "the colour search and the painted door search find it once")
    }
}

@Suite("Where a door can be: closing a wall between two walls, and not in a room")
struct MapOpeningPlacementTests {
    private let left = rectangle(CGRect(x: 0, y: 0, width: 40, height: 8))
    private let right = rectangle(CGRect(x: 64, y: 0, width: 40, height: 8))
    private let gap = rectangle(CGRect(x: 40, y: 0, width: 24, height: 8))

    @Test("A door with a wall at each end is kept, one that touches a single wall is not")
    func needsTwoWalls() {
        let beyond = rectangle(CGRect(x: 90, y: 0, width: 24, height: 8))

        let kept = MapOpeningPlacement.closing([gap, beyond], between: [left, right], notIn: [])

        #expect(kept == [gap], "the second door has a wall only at its start")
    }

    @Test("A door that has the same wall at both ends does not close anything")
    func notTheSameWall() {
        let long = rectangle(CGRect(x: 0, y: 0, width: 100, height: 8))

        #expect(MapOpeningPlacement.closing([rectangle(CGRect(x: 40, y: 0, width: 24, height: 8))], between: [long], notIn: []).isEmpty)
    }

    @Test("A door far from every wall is not kept")
    func farFromWalls() {
        let floating = rectangle(CGRect(x: 200, y: 100, width: 24, height: 8))

        #expect(MapOpeningPlacement.closing([floating], between: [left, right], notIn: []).isEmpty)
    }

    @Test("A door inside a room is dropped, a door on the room's edge is kept")
    func notInARoom() {
        let roomAround = rectangle(CGRect(x: -20, y: -40, width: 160, height: 100))
        let roomAbove = rectangle(CGRect(x: -20, y: -40, width: 160, height: 44))

        #expect(MapOpeningPlacement.closing([gap], between: [left, right], notIn: [roomAround]).isEmpty)
        #expect(MapOpeningPlacement.closing([gap], between: [left, right], notIn: [roomAbove]) == [gap], "half of it is outside")
    }

    @Test("The door and window search keep what is between two walls and drop the others")
    func inTheSearch() async throws {
        let picture = paintedDoorsPicture()
        let input = MapWallSearchInput(
            image: picture.cgImage,
            canvasSize: CGSize(width: picture.width, height: picture.height),
            imageSize: CGSize(width: picture.width, height: picture.height),
            degrees: 0
        )
        let pieces = [
            rectangle(CGRect(x: 20, y: 100, width: 60, height: 12)),
            rectangle(CGRect(x: 110, y: 100, width: 70, height: 12)),
            rectangle(CGRect(x: 220, y: 100, width: 80, height: 12))
        ]
        let drawn = rectangle(CGRect(x: 80, y: 100, width: 30, height: 12))

        let byPicture = await MapWallSuggestionSearch.walls(for: MapWallSuggestionRequest(kind: .door, seed: drawn, covered: [], walls: pieces), in: input)
        #expect(byPicture.contains { abs(center($0).x - 200) < 4 })

        let oneEnd = [pieces[0], pieces[2]]
        let unclosed = await MapWallSuggestionSearch.walls(for: MapWallSuggestionRequest(kind: .door, seed: drawn, covered: [], walls: oneEnd), in: input)
        #expect(!unclosed.contains { abs(center($0).x - 200) < 4 }, "no wall at its start")

        // A window is held to the same rules.
        let windows = await MapWallSuggestionSearch.walls(for: MapWallSuggestionRequest(kind: .window, seed: drawn, covered: [], walls: pieces), in: input)
        #expect(windows.contains { abs(center($0).x - 200) < 4 })
        let unclosedWindows = await MapWallSuggestionSearch.walls(for: MapWallSuggestionRequest(kind: .window, seed: drawn, covered: [], walls: oneEnd), in: input)
        #expect(!unclosedWindows.contains { abs(center($0).x - 200) < 4 })
    }
}

@Suite("Finding the rooms the walls enclose")
struct MapRoomSuggesterTests {
    private let canvas = CGSize(width: 320, height: 240)

    @Test("Each room between the walls is found, up to one pixel past the middle of the wall")
    func findsBothRooms() {
        let rooms = MapRoomSuggester.rooms(structures: buildingWalls(), rooms: [], canvasSize: canvas)

        #expect(rooms.count == 2)
        let left = bounds(rooms[0]), right = bounds(rooms[1])
        // The left room runs from one pixel outside the middle of the outer wall (24 - 1) to one pixel past the middle of the
        // wall between the rooms (144 + 1), the right room the same from the other side.
        #expect(abs(left.minX - 23) < 1.6 && abs(left.maxX - 145) < 1.6)
        #expect(abs(right.minX - 143) < 1.6 && abs(right.maxX - 277) < 1.6)
        #expect(abs(left.minY - 23) < 1.6 && abs(left.maxY - 177) < 1.6)
        #expect(rooms.allSatisfy { $0.count == 4 }, "a rectangle has four corners")
        #expect(right.minX < left.maxX, "the rooms overlap in the wall between them")
    }

    @Test("A gap in a wall lets the room out, and a door in the gap closes it again")
    func doorsClose() {
        var walls = buildingWalls()
        // Cut a doorway in the wall between the rooms: a wall piece above it and one below it.
        walls[4] = rectangle(CGRect(x: 140, y: 20, width: 8, height: 50))
        walls.append(rectangle(CGRect(x: 140, y: 110, width: 8, height: 70)))
        // The two rooms are now one, with a doorway.
        let open = MapRoomSuggester.rooms(structures: walls, rooms: [], canvasSize: canvas)
        #expect(open.count == 1, "one room with a doorway between the halves")

        // A gap in the outer wall opens the whole building to the outside.
        var leaking = buildingWalls()
        leaking[3] = rectangle(CGRect(x: 272, y: 20, width: 8, height: 50))
        leaking.append(rectangle(CGRect(x: 272, y: 110, width: 8, height: 70)))
        let leaked = MapRoomSuggester.rooms(structures: leaking, rooms: [], canvasSize: canvas)
        #expect(leaked.count == 1, "only the left room is still closed")
        #expect(abs(center(leaked[0]).x - 84) < 5)

        // A door in the outer gap closes it.
        leaking.append(rectangle(CGRect(x: 272, y: 70, width: 8, height: 40)))
        #expect(MapRoomSuggester.rooms(structures: leaking, rooms: [], canvasSize: canvas).count == 2)
    }

    @Test("A room the map has already is not suggested again")
    func existingRooms() {
        let all = MapRoomSuggester.rooms(structures: buildingWalls(), rooms: [], canvasSize: canvas)

        let rest = MapRoomSuggester.rooms(structures: buildingWalls(), rooms: [all[0]], canvasSize: canvas)

        #expect(rest.count == 1)
        #expect(abs(center(rest[0]).x - center(all[1]).x) < 2)
    }

    @Test("An area that no door leads into is closed ground, not a room, once the map has a door a room touches")
    func areaWithoutADoorIsClosed() {
        // A door in the outer wall of the left room: the right room has none.
        let door = rectangle(CGRect(x: 20, y: 90, width: 8, height: 24))

        let areas = MapRoomSuggester.areas(structures: buildingWalls() + [door], doors: [door], rooms: [], canvasSize: canvas)

        #expect(areas.rooms.count == 1)
        #expect(areas.closed.count == 1)
        #expect(center(areas.rooms[0]).x < 140 && center(areas.closed[0]).x > 140)
    }

    @Test("Without any door every enclosed area is a room")
    func noDoorsNoClosedAreas() {
        let areas = MapRoomSuggester.areas(structures: buildingWalls(), doors: [], rooms: [], canvasSize: canvas)

        #expect(areas.rooms.count == 2)
        #expect(areas.closed.isEmpty)
    }

    @Test("The search adds the closed area and the ground around the rooms as fills, and not a second time when the map has one")
    func searchFindsFills() async {
        let door = rectangle(CGRect(x: 20, y: 90, width: 8, height: 24))
        var request = MapRoomSuggestionRequest(structures: buildingWalls() + [door], rooms: [], canvasSize: canvas, doors: [door])

        let result = await MapRoomSuggestionSearch.search(for: request)

        #expect(result.rooms.count == 1)
        #expect(result.fills.count == 2, "the closed room and the ground around the building")

        request.hasFill = true
        let withFill = await MapRoomSuggestionSearch.search(for: request)
        #expect(withFill.fills.count == 1, "only the closed room: the map has its ground already")
    }

    @Test("A generated place gives its rooms back, and no room is closed ground")
    func generatedMapIsScannedWithoutClosedRooms() {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .house
        settings.roomCount = 6
        settings.seed = 4
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let entries = layout.mapEntries()
        // Like the editor: furniture is no wall. A table or a cupboard against a wall can shut off a pocket of the room, which
        // would then count as ground that no door leads to.
        let structures = entries.filter { $0.isStructure && !$0.isFurniture }

        let areas = MapRoomSuggester.areas(
            structures: structures.map(\.coordinates),
            doors: structures.filter { $0.roomType == .door }.map(\.coordinates),
            rooms: [],
            canvasSize: layout.canvasSize
        )

        #expect(!areas.rooms.isEmpty)
        #expect(areas.closed.isEmpty, "every room of a generated place has a door")
    }

    @Test("Walls that do not enclose anything, and a map without walls, give no rooms")
    func nothingEnclosed() {
        let walls = [rectangle(CGRect(x: 20, y: 20, width: 260, height: 8)), rectangle(CGRect(x: 20, y: 20, width: 8, height: 160))]

        #expect(MapRoomSuggester.rooms(structures: walls, rooms: [], canvasSize: canvas).isEmpty)
        #expect(MapRoomSuggester.rooms(structures: [], rooms: [], canvasSize: canvas).isEmpty)
        #expect(MapRoomSuggester.rooms(structures: buildingWalls(), rooms: [], canvasSize: .zero).isEmpty)
    }

    @Test("A slit of a pixel where two drawn walls do not quite meet is no way out")
    func slitsAreClosed() {
        var walls = buildingWalls()
        // The right wall stops one unit short of the top wall's end.
        walls[3] = rectangle(CGRect(x: 272, y: 29, width: 8, height: 151))

        #expect(MapRoomSuggester.rooms(structures: walls, rooms: [], canvasSize: canvas).count == 2)
    }

    @Test("Gaps of a few pixels at the corners and joints of found walls are closed, a doorway is not, and the rooms stay the same")
    func gapsAtJointsAreClosed() {
        let sound = MapRoomSuggester.rooms(structures: buildingWalls(), rooms: [], canvasSize: canvas)
        // Every wall stops 6 units short of the next, as walls the wall search found do at their corners, and the wall in the
        // middle stops short of both the top and the bottom wall.
        let cracked = [
            rectangle(CGRect(x: 32, y: 20, width: 240, height: 8)),
            rectangle(CGRect(x: 28, y: 172, width: 244, height: 8)),
            rectangle(CGRect(x: 20, y: 34, width: 8, height: 132)),
            rectangle(CGRect(x: 272, y: 34, width: 8, height: 132)),
            rectangle(CGRect(x: 140, y: 34, width: 8, height: 132))
        ]

        let found = MapRoomSuggester.rooms(structures: cracked, rooms: [], canvasSize: canvas)

        #expect(found.count == 2)
        // The corners at the cracks are rough, within the thickness of the wall; the sides are where they were.
        // Side by side, so the left one first: the order of rooms with the same height is not fixed.
        for (room, expected) in zip(found.sorted { bounds($0).minX < bounds($1).minX }, sound.sorted { bounds($0).minX < bounds($1).minX }) {
            #expect(abs(bounds(room).minX - bounds(expected).minX) < 8 && abs(bounds(room).maxX - bounds(expected).maxX) < 8)
            #expect(abs(bounds(room).minY - bounds(expected).minY) < 8 && abs(bounds(room).maxY - bounds(expected).maxY) < 8)
        }

        // A doorway as wide as a person is not a crack: the rooms are not closed by it.
        var doorway = cracked
        doorway[4] = rectangle(CGRect(x: 140, y: 34, width: 8, height: 40))
        doorway.append(rectangle(CGRect(x: 140, y: 100, width: 8, height: 66)))
        #expect(MapRoomSuggester.rooms(structures: doorway, rooms: [], canvasSize: canvas).count == 1)
    }

    @Test("A room that is not a rectangle gets the corners of its shape, and the open space beside it is not a room")
    func lShapedRoom() {
        // An L: the right half of the building is walled only at the bottom, the space above it is open to the outside.
        let walls = [
            rectangle(CGRect(x: 20, y: 20, width: 140, height: 8)),
            rectangle(CGRect(x: 20, y: 20, width: 8, height: 160)),
            rectangle(CGRect(x: 20, y: 172, width: 260, height: 8)),
            rectangle(CGRect(x: 272, y: 100, width: 8, height: 80)),
            rectangle(CGRect(x: 152, y: 20, width: 8, height: 88)),
            rectangle(CGRect(x: 152, y: 100, width: 128, height: 8))
        ]

        let rooms = MapRoomSuggester.rooms(structures: walls, rooms: [], canvasSize: canvas)

        #expect(rooms.count == 1, "only the L is closed")
        #expect(rooms.first?.count == 6, "an L has six corners")
    }

    @Test("A large map is read at a lower resolution, and its rooms are still found")
    func largeCanvas() {
        let scaled = buildingWalls().map { $0.map { CGPoint(x: $0.x * 20, y: $0.y * 20) } }

        let rooms = MapRoomSuggester.rooms(structures: scaled, rooms: [], canvasSize: CGSize(width: 6400, height: 4800))

        #expect(rooms.count == 2)
    }

    @Test("Areas are 4-connected and an outline follows the pixels' corners")
    func outlines() {
        // Two pixels that touch at a corner are two areas.
        var diagonal = [Bool](repeating: false, count: 4 * 4)
        diagonal[0] = true
        diagonal[5] = true
        #expect(MapWallGeometry.areas(of: diagonal, width: 4, height: 4).sizes == [1, 1])

        // A 3 x 3 block with a hole in the middle has the outline of its four corners: the hole is left out.
        var block = [Bool](repeating: false, count: 5 * 5)
        for y in 1...3 { for x in 1...3 { block[y * 5 + x] = true } }
        block[2 * 5 + 2] = false
        let outline = MapWallGeometry.outline(of: block, width: 5, height: 5)
        #expect(Set(outline) == [CGPoint(x: 1, y: 1), CGPoint(x: 4, y: 1), CGPoint(x: 4, y: 4), CGPoint(x: 1, y: 4)])
        #expect(MapWallGeometry.outline(of: [Bool](repeating: false, count: 9), width: 3, height: 3).isEmpty)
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

    private let request = MapWallSuggestionRequest(kind: .wall, seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])

    @Test("The scan reads the picture and gives every wall in canvas coordinates, nearest first")
    func scansThePicture() async {
        let model = MapWallSuggestionModel()

        let found = await model.suggestions(for: request, input: input(uShape()))

        #expect(found.count == 3)
        #expect(found.allSatisfy { $0.count == 4 })
        #expect(found.first.map { abs(center($0).y - 44) < 4 } == true, "the rest of the top wall comes first")
    }

    @Test("A scan follows the walls all the way round, to the end of a spiral")
    func scanFollowsASpiral() async {
        var picture = WallPicture(width: 320, height: 320)
        picture.rectangles = [
            (CGRect(x: 20, y: 20, width: 260, height: 8), stone),
            (CGRect(x: 272, y: 20, width: 8, height: 260), stone),
            (CGRect(x: 60, y: 272, width: 220, height: 8), stone),
            (CGRect(x: 60, y: 60, width: 8, height: 220), stone),
            (CGRect(x: 60, y: 60, width: 160, height: 8), stone)
        ]
        let model = MapWallSuggestionModel()
        let seed = MapWallSuggestionRequest(kind: .wall, seed: rectangle(CGRect(x: 18, y: 18, width: 82, height: 12)), covered: [])

        let found = await model.suggestions(for: seed, input: input(picture))

        // The whole chain is found: the last wall of the spiral reaches x 220 at y 64.
        #expect(found.contains { wall in wall.allSatisfy { $0.y < 80 } && wall.contains { $0.x > 200 && $0.x < 225 } && wall.contains { $0.x < 80 } })
        #expect(found.count >= 5)
    }

    @Test("A wall that was removed is not found again, one that was taken and then deleted neither")
    func removedAndDeletedStayAway() async throws {
        let model = MapWallSuggestionModel()
        let found = await model.suggestions(for: request, input: input(uShape()))
        model.showPending(found, as: .wall)
        let removed = try #require(model.pending.first)
        let taken = try #require(model.pending.last)

        model.remove(removed.id)
        let entry = try #require(model.take(taken.id))
        #expect(entry.roomType == .wall)
        #expect(entry.displayState == DisplayStateMask.groupHidden.rawValue)
        #expect(entry.id == taken.id, "the wall keeps the id it had as a suggestion")
        model.noteDeleted(entry.id)
        model.invalidate()

        let again = await model.suggestions(for: request, input: input(uShape()))
        #expect(again.count == 1, "only the one that was neither removed nor deleted is left")
    }

    @Test("Deleting a wall that was not suggested rejects nothing")
    func deleteOfOtherEntry() async {
        let model = MapWallSuggestionModel()
        let found = await model.suggestions(for: request, input: input(uShape()))

        model.noteDeleted(UUID())

        let again = await model.suggestions(for: request, input: input(uShape()))
        #expect(again == found)
    }

    @Test("A pending wall is found at a point on it, and its menu is opened and closed")
    func hitAndSelect() async throws {
        let model = MapWallSuggestionModel()
        model.showPending(await model.suggestions(for: request, input: input(uShape())), as: .wall)
        let first = try #require(model.pending.first)
        let middle = center(first.coordinates)

        #expect(model.pendingWallId(at: middle, tolerance: 2) == first.id)
        #expect(model.pendingWallId(at: CGPoint(x: 150, y: 120), tolerance: 2) == nil, "the floor inside the U")

        model.select(first.id, at: middle)
        #expect(model.selectedId == first.id)
        #expect(model.selectionAnchor == middle)
        model.clearSelection()
        #expect(model.selectedId == nil)
        model.select(UUID(), at: .zero)
        #expect(model.selectedId == nil, "no menu for a wall that is not pending")
    }

    /// A picture with many scratches of the colour of the wall, like cracks, grout and furniture outlines in a photo.
    private func scratchedPicture(scratches: Int) -> WallPicture {
        var picture = WallPicture(width: 320, height: 240)
        picture.rectangles = [(CGRect(x: 20, y: 38, width: 280, height: 12), stone)]
        var state: UInt64 = 987_654_321
        func next(_ range: ClosedRange<Double>) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + Double(state >> 33) / Double(1 << 31) * (range.upperBound - range.lowerBound)
        }
        for _ in 0..<scratches {
            let length = next(15...60), thickness = next(3...6)
            let origin = CGPoint(x: next(20...260), y: next(60...220))
            let isHorizontal = next(0...1) < 0.5
            picture.rectangles.append((CGRect(x: origin.x, y: origin.y, width: isHorizontal ? length : thickness, height: isHorizontal ? thickness : length), stone))
        }
        return picture
    }

    @Test("A picture full of scratches gives a limited number of suggestions, not hundreds")
    func scratchesAreCapped() async {
        let request = MapWallSuggestionRequest(kind: .wall, seed: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), covered: [])

        let found = await MapWallSuggestionSearch.walls(for: request, in: input(scratchedPicture(scratches: 250)))

        #expect(found.count <= MapWallSuggestionSearch.maximumShapes)
        #expect(!found.isEmpty)
    }

    @Test("A search with no time left still does its first round, and finds no more than a search with time")
    func zeroBudget() async {
        let picture = uShape()

        let hurried = await MapWallSuggestionSearch.walls(for: request, in: input(picture), budget: .zero)
        let patient = await MapWallSuggestionSearch.walls(for: request, in: input(picture))

        #expect(!hurried.isEmpty)
        #expect(hurried.count <= patient.count)
    }

    @Test("The walls of a scan appear about six seconds apart in all, never faster than 15 ms or slower than 150 ms each")
    func revealPace() {
        #expect(MapWallSuggestionSearch.revealDelay(count: 1) == .milliseconds(150))
        #expect(MapWallSuggestionSearch.revealDelay(count: 60) == .milliseconds(100))
        #expect(MapWallSuggestionSearch.revealDelay(count: 5_000) == .milliseconds(15))
        #expect(MapWallSuggestionSearch.revealDelay(count: 0) == .milliseconds(15))
    }

    @Test("A scan counts what it put up, and keeps what waited until it has something")
    func scanLifecycle() {
        let model = MapWallSuggestionModel()
        model.showPending([rectangle(CGRect(x: 0, y: 0, width: 10, height: 10))], as: .door)

        model.beginScan(as: .wall)
        #expect(model.scan == MapWallScan(type: .wall, phase: .searching, found: 0))
        #expect(model.isScanning)
        #expect(model.pending(for: .door).count == 1, "a scan that finds nothing leaves what waits")

        model.beginRevealing(replacingPending: true)
        #expect(model.pending.isEmpty, "the walls found take its place")
        model.appendPending(rectangle(CGRect(x: 20, y: 40, width: 10, height: 8)))
        model.appendPending(rectangle(CGRect(x: 40, y: 40, width: 10, height: 8)))
        #expect(model.scan?.found == 2)
        #expect(model.pending(for: .wall).count == 2)
        #expect(model.isScanning)

        model.finishScan()
        #expect(model.scan?.phase == .finished)
        #expect(!model.isScanning, "the dialog waits for OK, the Scan button is free")
        model.endScan()
        #expect(model.scan == nil)
        #expect(model.pending.count == 2, "closing the dialog keeps the walls")

        let taken = model.takeAll()
        #expect(taken.count == 2)
        #expect(taken.allSatisfy { $0.roomType == .wall })
        #expect(model.pending.isEmpty)
    }

    @Test("Ending a scan that is still running closes it, and a late answer of it is ignored")
    func endRunningScan() {
        let model = MapWallSuggestionModel()
        model.beginScan(as: .wall)
        let id = model.scanId
        model.beginRevealing(replacingPending: true)
        model.appendPending(rectangle(CGRect(x: 20, y: 40, width: 10, height: 8)))

        model.endScan()

        #expect(model.scan == nil)
        #expect(model.scanId != id, "the stopped scan can tell that it is no longer the one")
        #expect(model.pending.count == 1)
        model.appendPending(rectangle(CGRect(x: 40, y: 40, width: 10, height: 8)))
        #expect(model.pending.count == 1, "nothing is put up without a scan")
    }

    @Test("A request without a picture clears what was found and what waits")
    func clears() async {
        let model = MapWallSuggestionModel()
        model.showPending(await model.suggestions(for: request, input: input(uShape())), as: .wall)

        model.search(nil, input: nil)
        #expect(model.candidates.isEmpty)
        model.invalidate()
        #expect(model.pending.isEmpty)
    }
}

@MainActor
@Suite("+ adds the next wall of the picture", .serialized)
struct MapWallSuggestionEditorTests {
    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let map: MapModel
        let router: MapEditorActionRouter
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
        let router = MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: controller,
            map: map,
            root: root
        )
        session.installActionRouter(router)
        // The tests look at what a scan finds, not at how it shows: no pause between walls, and what is found waits to be
        // confirmed one by one, which several tests do.
        session.wallSuggestions.pacesReveal = false
        session.wallSuggestions.takesOverFound = false
        return Context(controller: controller, session: session, map: map, router: router)
    }

    /// Where a point of the map is on the screen.
    private func viewportPoint(_ point: CGPoint, _ context: Context) -> CGPoint {
        context.session.viewport.geometry.viewportPoint(fromContent: point, transform: context.session.viewport.transform)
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
        #expect(context.controller.wallSuggestionRequest(editorModel: context.session) == nil, "no door has a shape yet")
        _ = first
    }

    @Test("The Scan button scans the picture and puts every wall it finds up as pending, and adds no entry")
    func scanFindsWalls() async throws {
        let context = makeContext(picture: uShape())
        let first = try drawFirstWall(context)
        let entriesBefore = try #require(context.session.workingCopy).entries.count

        let found = await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(found)
        let suggestions = context.session.wallSuggestions
        #expect(suggestions.pending.count == 3, "the rest of the top wall, the right wall and the bottom wall")
        #expect(suggestions.pending.allSatisfy { $0.roomType == .wall })
        #expect(context.session.workingCopy?.entries.count == entriesBefore, "nothing is a wall of the map yet")
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == first, "the wall drawn stays the one edited")
        #expect(!suggestions.isScanning)
    }

    @Test("The scan dialog counts the walls found, stays until OK, and OK keeps the walls")
    func scanDialogLifecycle() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        let suggestions = context.session.wallSuggestions
        #expect(suggestions.scan == nil)

        await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(suggestions.scan == MapWallScan(type: .wall, phase: .finished, found: 3))
        #expect(!suggestions.isScanning)

        context.controller.dismissScan(editorModel: context.session)
        #expect(suggestions.scan == nil)
        #expect(suggestions.pending.count == 3)
    }

    @Test("A scan that finds nothing ends with a dialog that says 0, and leaves the walls that waited")
    func scanDialogNothingFound() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context)
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let suggestions = context.session.wallSuggestions

        let found = await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(!found)
        #expect(suggestions.scan == MapWallScan(type: .wall, phase: .finished, found: 0))
    }

    @Test("What a scan found becomes walls of the map when it ends, in one undo step, and the viewport stays")
    func scanTakesOverFound() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        let session = context.session
        session.wallSuggestions.takesOverFound = true
        let entriesBefore = try #require(session.workingCopy).entries.count
        let viewportBefore = session.viewport.transform

        let found = await context.controller.scanForSuggestions(editorModel: session)

        #expect(found)
        #expect(session.wallSuggestions.pending.isEmpty, "nothing is left to confirm")
        #expect(session.wallSuggestions.scan == MapWallScan(type: .wall, phase: .finished, found: 3))
        let walls = try #require(session.workingCopy).entries
        #expect(walls.count == entriesBefore + 3)
        #expect(walls.suffix(3).allSatisfy { $0.roomType == .wall && $0.coordinates.count == 4 })
        #expect(session.viewport.transform == viewportBefore, "the view does not follow the walls")

        #expect(context.controller.undo(editorModel: session))
        #expect(session.workingCopy?.entries.count == entriesBefore, "all of them in one step")
    }

    @Test("Stop takes over the walls found so far, and stops")
    func stopTakesOverWhatIsUp() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        let session = context.session
        let suggestions = session.wallSuggestions
        suggestions.pacesReveal = true
        suggestions.takesOverFound = true
        let entriesBefore = try #require(session.workingCopy).entries.count

        context.controller.startScan(editorModel: session)
        #expect(await awaitCondition { (suggestions.scan?.found ?? 0) >= 1 })
        context.controller.stopScan(editorModel: session)

        let taken = (session.workingCopy?.entries.count ?? 0) - entriesBefore
        #expect((1..<3).contains(taken), "the walls up when Stop was pressed")
        #expect(suggestions.pending.isEmpty)
        #expect(suggestions.scan == nil)
        // The stopped scan adds nothing more.
        #expect(await conditionHolds(for: .milliseconds(400)) { (session.workingCopy?.entries.count ?? 0) - entriesBefore == taken })
    }

    @Test("Stop ends a scan between two walls: the walls up so far stay, a new scan can start")
    func stopInTheMiddle() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        let session = context.session
        let suggestions = session.wallSuggestions
        suggestions.pacesReveal = true

        context.controller.startScan(editorModel: session)
        #expect(await awaitCondition { (suggestions.scan?.found ?? 0) >= 1 })
        #expect(suggestions.isScanning)
        #expect(suggestions.scan?.phase == .revealing)

        context.controller.stopScan(editorModel: session)

        #expect(suggestions.scan == nil)
        #expect(!suggestions.isScanning)
        let kept = suggestions.pending.count
        #expect((1..<3).contains(kept), "stopped after the first wall, before the last")
        // The stopped scan puts nothing more up.
        #expect(await conditionHolds(for: .milliseconds(400)) { suggestions.pending.count == kept })

        suggestions.pacesReveal = false
        #expect(await context.controller.scanForSuggestions(editorModel: session))
        #expect(suggestions.pending.count == 3)
    }

    @Test("Scanning again replaces the pending walls, and + only adds an empty wall and leaves them")
    func scanAgainAndPlus() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pending.count == 3)

        #expect(await context.controller.scanForSuggestions(editorModel: context.session))
        #expect(context.session.wallSuggestions.pending.count == 3, "replaced, not added to")
        let pending = context.session.wallSuggestions.pending

        let added = try #require(context.controller.addEntry(editorModel: context.session))

        #expect(context.session.workingCopy?.entries.first { $0.id == added }?.coordinates.isEmpty == true)
        #expect(context.session.wallSuggestions.pending == pending, "the pending walls wait on")
    }

    @Test("The Scan button is on for a wall or window when one of that type with a shape is there, and for a door with two walls")
    func scanNeedsAnEntryOfTheType() async throws {
        let context = makeContext(picture: doorsPicture())
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        #expect(!context.controller.canScan(editorModel: context.session), "no wall yet")
        #expect(await context.controller.scanForSuggestions(editorModel: context.session) == false)

        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(!context.controller.canScan(editorModel: context.session), "a wall without a shape is nothing to scan from")
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 20, y: 40, width: 290, height: 8)), editorModel: context.session))
        #expect(context.controller.canScan(editorModel: context.session))

        context.controller.changeDrawingType(.door, editorModel: context.session)
        #expect(!context.controller.canScan(editorModel: context.session), "a wall is no door to scan from")
        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(drawnDoor, editorModel: context.session))
        #expect(!context.controller.canScan(editorModel: context.session), "a door closes a wall between two walls: one is too few")
        #expect(context.controller.wallSuggestionRequest(editorModel: context.session) == nil)

        context.controller.changeDrawingType(.wall, editorModel: context.session)
        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 340, y: 40, width: 80, height: 8)), editorModel: context.session))
        context.controller.changeDrawingType(.door, editorModel: context.session)
        #expect(context.controller.canScan(editorModel: context.session), "two walls and a door")
        let request = try #require(context.controller.wallSuggestionRequest(editorModel: context.session))
        #expect(request.seed == drawnDoor && request.walls.count == 2)

        context.controller.changeDrawingType(.window, editorModel: context.session)
        #expect(!context.controller.canScan(editorModel: context.session), "a window needs a window to look like")
        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 99, y: 38, width: 32, height: 12)), editorModel: context.session))
        #expect(context.controller.canScan(editorModel: context.session), "two walls and a window")
        let windowRequest = try #require(context.controller.wallSuggestionRequest(editorModel: context.session))
        #expect(windowRequest.kind == .window && windowRequest.walls.count == 2)
    }

    @Test("Confirming a pending wall makes it a wall of the map with its outline, one undo step, and keeps the edited wall")
    func confirm() async throws {
        let context = makeContext(picture: uShape())
        let first = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)

        #expect(context.controller.confirmPendingWall(wall.id, edit: false, editorModel: context.session))

        let stored = try #require(context.session.workingCopy?.entries.first { $0.id == wall.id })
        #expect(stored.roomType == .wall)
        #expect(stored.coordinates == wall.coordinates)
        #expect(stored.displayState == DisplayStateMask.groupHidden.rawValue)
        #expect(context.session.wallSuggestions.pending.count == 2)
        #expect(context.session.structures.contains { $0.id == wall.id }, "drawn as a structure")
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == first)
        #expect(!context.controller.confirmPendingWall(wall.id, edit: false, editorModel: context.session), "only once")

        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.contains { $0.id == wall.id } == false)
    }

    @Test("Edit keeps the wall and makes it the one being edited, with its needles")
    func edit() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)

        context.session.route(.editPendingWall(wall.id))

        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == wall.id)
        #expect(context.session.editEntries.entries.first?.id == wall.id)
        #expect(context.session.editEntries.entries.first?.coordinates == wall.coordinates)
        #expect(context.session.workingCopy?.entries.contains { $0.id == wall.id } == true)
        #expect(!context.session.wallSuggestions.pending.contains { $0.id == wall.id })
    }

    @Test("Remove takes the pending wall away, adds nothing, and the next scan leaves it out")
    func remove() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let removed = try #require(context.session.wallSuggestions.pending.first)
        let entriesBefore = try #require(context.session.workingCopy).entries.count

        context.session.route(.removePendingWall(removed.id))

        #expect(context.session.wallSuggestions.pending.count == 2)
        #expect(context.session.workingCopy?.entries.count == entriesBefore)

        // Confirm the others, so nothing is pending: the next scan finds nothing but what was removed, which it leaves out.
        for wall in context.session.wallSuggestions.pending {
            #expect(context.controller.confirmPendingWall(wall.id, edit: false, editorModel: context.session))
        }
        let found = await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(!found)
        #expect(context.session.wallSuggestions.pending.isEmpty, "the removed wall is not suggested again")
    }

    @Test("A wall confirmed from a suggestion and then deleted is not suggested again")
    func deletedAfterConfirm() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)
        for pending in context.session.wallSuggestions.pending {
            context.controller.confirmPendingWall(pending.id, edit: false, editorModel: context.session)
        }

        #expect(context.controller.deleteStructure(entryId: wall.id, editorModel: context.session))
        context.session.wallSuggestions.invalidate()
        await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(context.session.wallSuggestions.pending.isEmpty, "the deleted wall is a hole in the walls, and still not suggested")
    }

    @Test("A tap on a pending wall opens its menu instead of adding a needle, and a tap elsewhere closes it")
    func tapOpensMenu() async throws {
        let context = makeContext(picture: uShape())
        let first = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)
        let pointsBefore = context.session.editEntries.entries.first?.coordinates.count
        let tapped = center(wall.coordinates)

        context.session.route(.canvasTap(viewportPoint(tapped, context)))

        #expect(context.session.wallSuggestions.selectedId == wall.id)
        #expect(context.session.wallSuggestions.selectionAnchor.x.isFinite)
        #expect(context.session.editEntries.entries.first?.coordinates.count == pointsBefore, "no point was added")
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == first)

        context.session.route(.canvasTap(viewportPoint(CGPoint(x: 150, y: 120), context)))
        #expect(context.session.wallSuggestions.selectedId == nil)
    }

    @Test("A double tap on a pending wall is found for the confirmation, one beside it is not")
    func doubleTapTarget() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)

        #expect(context.session.pendingWallId(atViewport: viewportPoint(center(wall.coordinates), context)) == wall.id)
        #expect(context.session.pendingWallId(atViewport: viewportPoint(CGPoint(x: 150, y: 120), context)) == nil)

        context.session.route(.confirmPendingWall(wall.id))
        #expect(context.session.workingCopy?.entries.contains { $0.id == wall.id } == true)
    }

    @Test("The pending walls belong to the wall drawing: switching the type hides them from taps")
    func onlyWhileDrawingWalls() async throws {
        let context = makeContext(picture: uShape())
        _ = try drawFirstWall(context)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let wall = try #require(context.session.wallSuggestions.pending.first)
        let point = viewportPoint(center(wall.coordinates), context)

        context.controller.changeDrawingType(.door, editorModel: context.session)

        #expect(context.session.pendingWallId(atViewport: point) == nil)
    }

    @Test("Without a picture to read, the Scan button finds nothing")
    func nothingWithoutPicture() async throws {
        let context = makeContext(picture: nil)
        _ = try drawFirstWall(context)

        let found = await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(!found)
        #expect(context.session.wallSuggestions.pending.isEmpty)
        #expect(!context.session.wallSuggestions.isScanning, "the spinner is gone")
    }

    @Test("+ adds an empty entry of every type and scans nothing")
    func plusAddsEmptyEntries() async throws {
        let context = makeContext(picture: uShape())
        let room = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == room }?.coordinates.isEmpty == true)
        #expect(context.session.wallSuggestions.pending.isEmpty)

        context.controller.changeDrawingType(.door, editorModel: context.session)
        let door = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == door }?.roomType == .door)
        #expect(context.session.wallSuggestions.pending.isEmpty)
    }

    /// Draws a wall along the top of `doorsPicture()` and then its first door, like a user would, and leaves the door being edited.
    /// Draws the wall of `doorsPicture()`, then a first door or window. A door or window closes a wall, so `splitWall` draws the
    /// wall as the pieces between the three wooden doors, or between the two glass windows.
    private func drawWallAndFirstDoor(
        _ context: Context,
        type: MapRoomType = .door,
        outline: [CGPoint] = drawnDoor,
        splitWall: Bool = false
    ) throws -> (wall: UUID, door: UUID) {
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let wall = try #require(context.controller.addEntry(editorModel: context.session))
        // The wooden doors are at x 60, 140 and 230 (24 wide), the glass windows at 100 and 180 (30 wide).
        let doorPieces = [CGRect(x: 20, y: 40, width: 40, height: 8), CGRect(x: 84, y: 40, width: 56, height: 8),
                          CGRect(x: 164, y: 40, width: 66, height: 8), CGRect(x: 254, y: 40, width: 56, height: 8)]
        let windowPieces = [CGRect(x: 20, y: 40, width: 80, height: 8), CGRect(x: 130, y: 40, width: 50, height: 8),
                            CGRect(x: 210, y: 40, width: 100, height: 8)]
        let pieces = splitWall ? (type == .window ? windowPieces : doorPieces) : [CGRect(x: 20, y: 40, width: 290, height: 8)]
        #expect(context.controller.applyPencilRoom(rectangle(pieces[0]), editorModel: context.session))
        for piece in pieces.dropFirst() {
            _ = try #require(context.controller.addEntry(editorModel: context.session))
            #expect(context.controller.applyPencilRoom(rectangle(piece), editorModel: context.session))
        }
        context.controller.changeDrawingType(type, editorModel: context.session)
        let door = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(outline, editorModel: context.session))
        return (wall, door)
    }

    @Test("A door is searched for from the door drawn last, and only the other doors and windows are in the way, not the wall")
    func doorRequest() throws {
        let context = makeContext(picture: doorsPicture())
        let ids = try drawWallAndFirstDoor(context, splitWall: true)

        let request = try #require(context.controller.wallSuggestionRequest(editorModel: context.session))

        #expect(request.kind == .door)
        #expect(request.seed == drawnDoor)
        #expect(request.covered.isEmpty, "the wall the door lies in does not keep doors away")
        #expect(request.walls.count == 4, "a door is looked for between the walls")
        #expect(request.rooms.isEmpty)
        _ = ids

        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let wallRequest = try #require(context.controller.wallSuggestionRequest(editorModel: context.session))
        #expect(wallRequest.kind == .wall)
        #expect(wallRequest.covered.contains(drawnDoor), "a wall does not run over a door")
        #expect(wallRequest.covered.count == 4, "or over the other three walls")
    }

    @Test("Scanning for a door puts up every door like it as pending, of the door type, and adds no entry")
    func scanForDoors() async throws {
        let context = makeContext(picture: doorsPicture())
        let ids = try drawWallAndFirstDoor(context, splitWall: true)
        let entries = try #require(context.session.workingCopy).entries.count

        let found = await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(found)
        let suggestions = context.session.wallSuggestions
        #expect(suggestions.pending.count == 2)
        #expect(suggestions.pending.allSatisfy { $0.roomType == .door })
        #expect(suggestions.pending(for: .door).count == 2)
        #expect(suggestions.pending(for: .wall).isEmpty && suggestions.pending(for: .window).isEmpty, "shown only for their own type")
        #expect(context.session.workingCopy?.entries.count == entries)
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == ids.door)
    }

    @Test("A confirmed door is a door of the map, and a tap on a door of another type opens nothing")
    func confirmDoor() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context, splitWall: true)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let door = try #require(context.session.wallSuggestions.pending.first)
        let point = viewportPoint(center(door.coordinates), context)

        context.session.route(.canvasTap(point))
        #expect(context.session.wallSuggestions.selectedId == door.id)
        context.session.route(.confirmPendingWall(door.id))

        let stored = try #require(context.session.workingCopy?.entries.first { $0.id == door.id })
        #expect(stored.roomType == .door)
        #expect(stored.coordinates == door.coordinates)

        context.controller.changeDrawingType(.window, editorModel: context.session)
        #expect(context.session.pendingWallId(atViewport: point) == nil)
    }

    @Test("A window is searched for from the window drawn last, and finds windows")
    func plusScansForWindows() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context, type: .window, outline: rectangle(CGRect(x: 99, y: 38, width: 32, height: 12)), splitWall: true)

        await context.controller.scanForSuggestions(editorModel: context.session)

        let suggestions = context.session.wallSuggestions
        #expect(suggestions.pending.count == 1)
        #expect(suggestions.pending.first?.roomType == .window)
    }

    @Test("A window is only found between two walls: with one wall, the scan does not start")
    func windowsNeedTwoWalls() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context, type: .window, outline: rectangle(CGRect(x: 99, y: 38, width: 32, height: 12)))

        #expect(!context.controller.canScan(editorModel: context.session), "one wall and a window")
        #expect(await context.controller.scanForSuggestions(editorModel: context.session) == false)
        #expect(context.session.wallSuggestions.scan == nil, "no dialog came up")
        #expect(context.session.wallSuggestions.pending.isEmpty)
    }

    @Test("Pending doors are not shown while walls are drawn, and a scan that finds no wall leaves them")
    func pendingOfOtherTypeIsKept() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context, splitWall: true)
        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pendingType == .door)

        context.controller.changeDrawingType(.wall, editorModel: context.session)
        let found = await context.controller.scanForSuggestions(editorModel: context.session)

        // Nothing is left of the wall to find in the picture: the door is a door, and the wall is drawn.
        #expect(!found)
        #expect(context.session.wallSuggestions.pending(for: .wall).isEmpty)
        #expect(context.session.wallSuggestions.pending(for: .door).count == 2, "the doors wait on, hidden")
    }

    @Test("A door that was removed is not suggested again, and a wall at the same place is not affected")
    func removedDoorStaysAway() async throws {
        let context = makeContext(picture: doorsPicture())
        _ = try drawWallAndFirstDoor(context, splitWall: true)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let removed = try #require(context.session.wallSuggestions.pending.first)

        context.session.route(.removePendingWall(removed.id))
        context.session.wallSuggestions.invalidate()
        await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(context.session.wallSuggestions.pending.count == 1)
        #expect(context.session.wallSuggestions.pending.first?.coordinates != removed.coordinates)
    }

    /// Draws the walls of `buildingWalls()` as entries, the way a user would, and leaves the editor drawing walls.
    private func drawBuilding(_ context: Context) throws {
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        for wall in buildingWalls() {
            _ = try #require(context.controller.addEntry(editorModel: context.session))
            #expect(context.controller.applyPencilRoom(wall, editorModel: context.session))
        }
    }

    @Test("Switching to rooms suggests the rooms the walls enclose, as pending rooms that are no hidden structures")
    func roomsOnSwitch() async throws {
        let context = makeContext(picture: WallPicture())
        try drawBuilding(context)
        #expect(context.controller.roomSuggestionRequest(editorModel: context.session) == nil, "only while drawing rooms")

        context.controller.changeDrawingType(.room, editorModel: context.session)
        let request = try #require(context.controller.roomSuggestionRequest(editorModel: context.session))
        #expect(request.structures.count == 5 && request.rooms.isEmpty)
        let shown = await context.controller.scanForSuggestions(editorModel: context.session)

        #expect(shown)
        let suggestions = context.session.wallSuggestions
        #expect(suggestions.pending(for: .room).filter { $0.roomType == .room }.count == 2)
        #expect(suggestions.pending(for: .room).filter(\.isFill).count == 1, "and the ground around the building as a fill")
        #expect(suggestions.pending(for: .wall).isEmpty, "shown only for the rooms")
        #expect(suggestions.pending.filter { $0.roomType == .room }.allSatisfy { $0.displayState != DisplayStateMask.groupHidden.rawValue })
        #expect(suggestions.pending.filter(\.isFill).allSatisfy { $0.displayState == DisplayStateMask.groupHidden.rawValue })
        #expect(!suggestions.isScanning)
    }

    @Test("A tap inside a pending room opens its menu, a double tap target is found there, and none outside")
    func tapOnRoom() async throws {
        let context = makeContext(picture: WallPicture())
        try drawBuilding(context)
        context.controller.changeDrawingType(.room, editorModel: context.session)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let inside = viewportPoint(CGPoint(x: 80, y: 100), context)

        #expect(context.session.pendingWallId(atViewport: inside) != nil)
        let outside = try #require(context.session.pendingWallId(atViewport: viewportPoint(CGPoint(x: 300, y: 220), context)))
        #expect(context.session.wallSuggestions.pending.first { $0.id == outside }?.isFill == true, "outside the building is the fill")

        context.session.route(.canvasTap(inside))
        let selected = try #require(context.session.wallSuggestions.selectedId)
        #expect(context.session.wallSuggestions.pending.first { $0.id == selected }.map { MapWallRaster.centroid(of: $0.coordinates).x < 144 } == true)
    }

    @Test("A confirmed pending room is a room of the map, one undo step, and the next scan leaves it out")
    func confirmRoom() async throws {
        let context = makeContext(picture: WallPicture())
        try drawBuilding(context)
        context.controller.changeDrawingType(.room, editorModel: context.session)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let room = try #require(context.session.wallSuggestions.pending.first)

        context.session.route(.confirmPendingWall(room.id))

        let stored = try #require(context.session.workingCopy?.entries.first { $0.id == room.id })
        #expect(stored.roomType == .room && stored.coordinates == room.coordinates)
        #expect(context.session.entries.entries.contains { $0.id == room.id }, "drawn as a room")
        #expect(context.session.wallSuggestions.pending.count == 2, "the other room and the fill")
        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pending.count == 2, "the room that was confirmed is not suggested again")
        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.contains { $0.id == room.id } == false)
    }

    @Test("Edit on a pending room makes it the room being edited, and Remove keeps it from coming back")
    func editAndRemoveRoom() async throws {
        let context = makeContext(picture: WallPicture())
        try drawBuilding(context)
        context.controller.changeDrawingType(.room, editorModel: context.session)
        await context.controller.scanForSuggestions(editorModel: context.session)
        let pending = context.session.wallSuggestions.pending
        let kept = try #require(pending.first), removed = try #require(pending.dropFirst().first)

        context.session.route(.editPendingWall(kept.id))
        #expect(context.controller.editController.editorModel.sheetEditorModel.entryId == kept.id)
        #expect(context.session.editEntries.entries.first?.coordinates == kept.coordinates)

        context.session.route(.removePendingWall(removed.id))
        #expect(context.session.wallSuggestions.pending.map(\.roomType) == [.fill], "only the fill is left to confirm")
        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pending.map(\.roomType) == [.fill], "one is a room now, the other was removed")
    }

    @Test("The Scan button looks for rooms only when the map has more than three walls")
    func scanForRoomsNeedsFourWalls() async throws {
        let context = makeContext(picture: WallPicture())
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        context.controller.changeDrawingType(.room, editorModel: context.session)
        #expect(!context.controller.canScan(editorModel: context.session), "no walls")
        #expect(await context.controller.scanForSuggestions(editorModel: context.session) == false)

        // Three walls and a door and a window do not make a room.
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        for wall in buildingWalls().prefix(3) {
            _ = try #require(context.controller.addEntry(editorModel: context.session))
            #expect(context.controller.applyPencilRoom(wall, editorModel: context.session))
        }
        context.controller.changeDrawingType(.door, editorModel: context.session)
        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 272, y: 70, width: 8, height: 40)), editorModel: context.session))
        context.controller.changeDrawingType(.room, editorModel: context.session)
        #expect(!context.controller.canScan(editorModel: context.session), "three walls are too few, doors do not count")

        context.controller.changeDrawingType(.wall, editorModel: context.session)
        _ = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.controller.applyPencilRoom(buildingWalls()[3], editorModel: context.session))
        context.controller.changeDrawingType(.room, editorModel: context.session)
        #expect(context.controller.canScan(editorModel: context.session), "four walls")
        #expect(await context.controller.scanForSuggestions(editorModel: context.session))
        #expect(context.session.wallSuggestions.pending(for: .room).filter { $0.roomType == .room }.count == 1)
    }

    @Test("Scanning for rooms again replaces the pending rooms, and + adds an empty room beside them")
    func scanRoomsAgain() async throws {
        let context = makeContext(picture: WallPicture())
        try drawBuilding(context)
        context.controller.changeDrawingType(.room, editorModel: context.session)
        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pending(for: .room).count == 3, "two rooms and the fill")

        await context.controller.scanForSuggestions(editorModel: context.session)
        #expect(context.session.wallSuggestions.pending(for: .room).count == 3, "replaced, not added to")

        let added = try #require(context.controller.addEntry(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.first { $0.id == added }?.roomType == .room)
        #expect(context.session.wallSuggestions.pending(for: .room).count == 3, "the pending rooms wait on")
    }
}

private func isolatedDefaults() -> UserDefaults {
    UserDefaults(suiteName: "MapRoomOnboardingTests-\(UUID().uuidString)") ?? .standard
}

@MainActor
@Suite("The guide that leads through detecting the rooms: its steps")
struct MapRoomOnboardingModelTests {
    private func model(_ defaults: UserDefaults = isolatedDefaults()) -> MapRoomOnboardingModel {
        let model = MapRoomOnboardingModel()
        model.defaults = defaults
        return model
    }

    private func progress(
        _ type: MapRoomType,
        walls: Int = 0,
        doors: Int = 0,
        windows: Int = 0,
        scan: (type: MapRoomType, found: Int)? = nil
    ) -> MapRoomOnboardingProgress {
        MapRoomOnboardingProgress(
            drawingType: type,
            wallCount: walls,
            doorCount: doors,
            windowCount: windows,
            finishedScanType: scan?.type,
            finishedScanFound: scan?.found ?? 0
        )
    }

    @Test("It is offered once: an answer, or stopping, is remembered, also by a later start of the app")
    func offeredOnce() {
        let defaults = isolatedDefaults()
        let first = model(defaults)
        #expect(first.offer())
        #expect(first.step == .offer)
        #expect(!first.offer(), "already up")

        first.end()

        #expect(first.step == nil)
        #expect(first.isDone)
        #expect(!model(defaults).offer(), "not on another map, nor after a restart")
    }

    @Test("A guide that was accepted is remembered as offered, and stopping it ends it at any step")
    func stopAnywhere() {
        let defaults = isolatedDefaults()
        let guide = model(defaults)
        guide.offer()
        guide.accept(progress(.room))
        #expect(guide.step == .switchTo(.wall))
        #expect(model(defaults).isDone, "closing the editor now does not bring the offer back")

        guide.end()

        #expect(guide.step == nil)
    }

    @Test("Every step waits for the editor: switch to walls, draw one, scan, then the review waits for Continue")
    func wallSteps() {
        let guide = model()
        guide.offer()
        guide.accept(progress(.room))
        #expect(guide.step == .switchTo(.wall))

        guide.update(progress(.wall))
        #expect(guide.step == .draw(.wall))
        guide.update(progress(.wall, walls: 1))
        #expect(guide.step == .scan(.wall))
        guide.update(progress(.wall, walls: 1, scan: (.wall, 165)))
        #expect(guide.step == .reviewWalls(found: 165))
        guide.update(progress(.wall, walls: 166))
        #expect(guide.step == .reviewWalls(found: 165), "only the user's Continue goes on")

        guide.continueAfterReview()
        #expect(guide.step == .switchTo(.door))
    }

    @Test("A door needs a door and two walls, then a scan, and then the user is asked about windows")
    func doorSteps() {
        let guide = model()
        guide.offer()
        guide.accept(progress(.wall, walls: 5))
        #expect(guide.step == .switchTo(.door), "the walls are there")

        guide.update(progress(.door, walls: 5))
        #expect(guide.step == .draw(.door))
        guide.update(progress(.door, walls: 1, doors: 1))
        #expect(guide.step == .draw(.door), "one wall is too few for a door")
        guide.update(progress(.door, walls: 5, doors: 1))
        #expect(guide.step == .scan(.door))
        guide.update(progress(.door, walls: 5, doors: 15, scan: (.door, 14)))
        #expect(guide.step == .askWindows)
    }

    @Test("No windows: the rooms are the last step, and the guide finishes with the room scan")
    func noWindows() {
        let guide = model()
        guide.offer()
        guide.accept(progress(.door, walls: 5, doors: 14))
        #expect(guide.step == .askWindows, "the walls and doors are there")

        guide.answerWindows(false)
        #expect(guide.step == .switchTo(.room))
        guide.update(progress(.room, walls: 5, doors: 14))
        #expect(guide.step == .scan(.room))
        guide.update(progress(.room, walls: 5, doors: 14, scan: (.room, 13)))
        #expect(guide.step == .finished(found: 13))

        guide.end()
        #expect(guide.step == nil)
    }

    @Test("Windows: one window and a scan come before the rooms")
    func windowSteps() {
        let guide = model()
        guide.offer()
        guide.accept(progress(.door, walls: 5, doors: 14))

        guide.answerWindows(true)
        #expect(guide.step == .switchTo(.window))
        guide.update(progress(.window, walls: 5, doors: 14))
        #expect(guide.step == .draw(.window))
        guide.update(progress(.window, walls: 5, doors: 14, windows: 1))
        #expect(guide.step == .scan(.window))
        guide.update(progress(.window, walls: 5, doors: 14, windows: 3, scan: (.window, 2)))
        #expect(guide.step == .switchTo(.room))
    }

    @Test("A step the user left goes back to asking for its type, and a scan of another type does not count")
    func leavingAStep() {
        let guide = model()
        guide.offer()
        guide.accept(progress(.wall))
        guide.update(progress(.wall))
        #expect(guide.step == .draw(.wall))

        guide.update(progress(.door))
        #expect(guide.step == .switchTo(.wall))

        guide.update(progress(.wall, walls: 1))
        #expect(guide.step == .scan(.wall))
        guide.update(progress(.wall, walls: 1, scan: (.door, 4)))
        #expect(guide.step == .scan(.wall), "a door scan is not the wall scan")
    }

    @Test("A map that has walls and a door starts at the question about windows, one with fewer walls at the walls")
    func startsWhereTheMapIs() {
        #expect(MapRoomOnboardingModel.firstStep(for: progress(.room)) == .switchTo(.wall))
        #expect(MapRoomOnboardingModel.firstStep(for: progress(.room, walls: 3)) == .switchTo(.wall))
        #expect(MapRoomOnboardingModel.firstStep(for: progress(.room, walls: 4)) == .switchTo(.door))
        #expect(MapRoomOnboardingModel.firstStep(for: progress(.room, walls: 4, doors: 1)) == .askWindows)
    }

    @Test("Buttons only work at their step")
    func answersAtTheirStep() {
        let guide = model()
        guide.answerWindows(true)
        guide.continueAfterReview()
        guide.accept(progress(.room))
        #expect(guide.step == nil, "nothing was offered")

        guide.offer()
        guide.answerWindows(true)
        guide.continueAfterReview()
        #expect(guide.step == .offer)
    }
}

@MainActor
@Suite("The guide that leads through detecting the rooms: in the editor", .serialized)
struct MapRoomOnboardingEditorTests {
    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
    }

    private func makeContext(picture: WallPicture?, mode: MapMode = .edit, isTileEditor: Bool = false) -> Context {
        let width = picture?.width ?? 320, height = picture?.height ?? 240
        let map = MapModel(
            id: UUID(),
            name: "Onboarding Map",
            entries: [],
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: Double(width),
            height: Double(height),
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: picture.map { akImage($0.cgImage) } ?? AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 400),
            configuration: MapEditorConfiguration(mode: mode, displayMode: .master, isTileEditor: isTileEditor)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        session.installActionRouter(MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: controller,
            map: map,
            root: root
        ))
        session.roomOnboarding.defaults = isolatedDefaults()
        session.wallSuggestions.pacesReveal = false
        return Context(controller: controller, session: session)
    }

    @Test("It is offered on a photo map without rooms, once")
    func offeredOnAPhotoMap() {
        let context = makeContext(picture: uShape())

        context.controller.offerRoomOnboarding(editorModel: context.session)

        #expect(context.session.roomOnboarding.step == .offer)
        context.session.roomOnboarding.end()
        context.controller.offerRoomOnboarding(editorModel: context.session)
        #expect(context.session.roomOnboarding.step == nil, "not again")
    }

    @Test("It is not offered without a picture, on a tile map, when only watching, or when the map has a room")
    func notOffered() throws {
        let noPicture = makeContext(picture: nil)
        noPicture.controller.offerRoomOnboarding(editorModel: noPicture.session)
        #expect(noPicture.session.roomOnboarding.step == nil, "no picture to scan")

        let tiles = makeContext(picture: uShape(), isTileEditor: true)
        tiles.controller.offerRoomOnboarding(editorModel: tiles.session)
        #expect(tiles.session.roomOnboarding.step == nil, "a tile map")

        let game = makeContext(picture: uShape(), mode: .gameMaster)
        game.controller.offerRoomOnboarding(editorModel: game.session)
        #expect(game.session.roomOnboarding.step == nil, "not the editor")

        let withRoom = makeContext(picture: uShape())
        _ = try #require(withRoom.controller.addEntry(coordinates: rectangle(CGRect(x: 20, y: 20, width: 100, height: 80)), editorModel: withRoom.session))
        withRoom.controller.offerRoomOnboarding(editorModel: withRoom.session)
        #expect(withRoom.session.roomOnboarding.step == nil, "the map has a room")
    }

    @Test("A map that has walls and doors but no room is offered the guide")
    func wallsButNoRoom() throws {
        let context = makeContext(picture: uShape())
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        _ = try #require(context.controller.addEntry(coordinates: rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), editorModel: context.session))

        context.controller.offerRoomOnboarding(editorModel: context.session)

        #expect(context.session.roomOnboarding.step == .offer)
    }

    @Test("The guide follows the editor from Yes to the review of the walls the scan found")
    func followsTheEditor() async throws {
        let context = makeContext(picture: uShape())
        let session = context.session
        context.controller.offerRoomOnboarding(editorModel: session)
        context.controller.acceptRoomOnboarding(editorModel: session)
        #expect(session.roomOnboarding.step == .switchTo(.wall))

        context.controller.changeDrawingType(.wall, editorModel: session)
        context.controller.updateRoomOnboarding(editorModel: session)
        #expect(session.roomOnboarding.step == .draw(.wall))

        _ = try #require(context.controller.addEntry(editorModel: session))
        #expect(context.controller.applyPencilRoom(rectangle(CGRect(x: 20, y: 38, width: 80, height: 12)), editorModel: session))
        context.controller.updateRoomOnboarding(editorModel: session)
        #expect(session.roomOnboarding.step == .scan(.wall))
        #expect(session.roomOnboarding.progress.wallCount == 1)

        #expect(await context.controller.scanForSuggestions(editorModel: session))
        context.controller.updateRoomOnboarding(editorModel: session)
        #expect(session.roomOnboarding.step == .reviewWalls(found: 3))
        #expect(session.roomOnboarding.progress.wallCount == 4, "the walls the scan found are part of the map")
    }

    @Test("The guide reads nothing from the editor while it is not running")
    func idleReadsNothing() {
        let context = makeContext(picture: uShape())

        #expect(context.controller.roomOnboardingProgress(editorModel: context.session) == MapRoomOnboardingProgress())
    }
}
#endif
