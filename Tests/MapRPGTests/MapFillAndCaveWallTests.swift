// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Fill outline, cave walls and stairs")
struct MapFillAndCaveWallTests {
    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }

    @Test("The outline of a fill has no line from the corner to the rooms inside it")
    func fillOutlineSkipsTheBridges() {
        // Given two rooms in a canvas: the ground around them is one polygon, joined by out-and-back lines.
        let canvas = CGSize(width: 400, height: 300)
        let rooms = [rect(50, 50, 100, 100), rect(220, 120, 120, 120)]
        let fill = MapGeneratorSurroundings.coordinates(canvas: canvas, rooms: rooms)
        #expect(!fill.isEmpty)

        // When its outline is made.
        let outline = MapFillOutline.path(of: fill)

        // Then no part of the outline runs between the loops: every point of it lies on the canvas border or a room's border.
        let borders = rooms.map { CGRect(x: $0[0].x, y: $0[0].y, width: $0[2].x - $0[0].x, height: $0[2].y - $0[0].y) }
        var pieces: [(CGPoint, CGPoint)] = []
        var last: CGPoint?
        var start: CGPoint?
        outline.forEach { element in
            switch element {
            case let .move(to: point): last = point; start = point
            case let .line(to: point):
                if let last { pieces.append((last, point)) }
                last = point
            case .closeSubpath:
                if let last, let start { pieces.append((last, start)) }
            default: break
            }
        }
        #expect(!pieces.isEmpty)
        for (from, to) in pieces {
            let middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            let onCanvas = middle.x < 3 || middle.y < 3 || middle.x > canvas.width - 3 || middle.y > canvas.height - 3
            let onRoom = borders.contains { $0.insetBy(dx: -4, dy: -4).contains(middle) && !$0.insetBy(dx: 4, dy: 4).contains(middle) }
            #expect(onCanvas || onRoom)
        }
    }

    @Test("A polygon without bridges keeps all its edges")
    func plainPolygonIsKept() {
        let polygon = rect(0, 0, 10, 10)
        var count = 0
        MapFillOutline.path(of: polygon).forEach { if case .line = $0 { count += 1 } }
        #expect(count == 3 || count == 4)
    }

    @Test("A cave has one wall for every stretch between two ways in, not one for every segment", arguments: [1, 2, 3, 4])
    func caveWallsAreJoined(_ seed: Int) {
        var settings = MapGeneratorSettings()
        settings.structure = .cave
        settings.purpose = .caverns
        settings.roomCount = 8
        settings.seed = UInt64(seed)
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan)
        let pieces = layout.pieces.filter { $0.kind == .wall }
        #expect(pieces.count > 10)

        let separate = layout.mapEntries().filter { $0.roomType == .wall }
        let joined = layout.mapEntries(joinsWalls: true).filter { $0.roomType == .wall }

        #expect(separate.count == pieces.count)
        #expect(!joined.isEmpty)
        #expect(joined.count < pieces.count / 4)
        // The polygon is a band along the line: it holds the points of both sides.
        #expect(joined.allSatisfy { $0.coordinates.count >= 4 && $0.coordinates.count.isMultiple(of: 2) })
        #expect(joined.allSatisfy { ($0.standingHeight ?? 0) > 0 })
    }

    @Test("A room of a cave follows the wall's middle line instead of the squares", arguments: [1, 2, 3, 4])
    func caveRoomsFollowTheWall(_ seed: Int) {
        var settings = MapGeneratorSettings()
        settings.structure = .cave
        settings.purpose = .caverns
        settings.roomCount = 8
        settings.seed = UInt64(seed)
        let result = MapGeneratorBuilder.generate(settings)
        var cutRooms = 0
        for room in result.plan.rooms {
            #expect(room.outline.count >= 3)
            // Every corner of a room that is not a corner of a square lies off the grid: the room was cut along the rock.
            let isOffGrid = room.outline.contains { point in
                let cell = MapGeneratorBuilder.cellMeters
                let x = Double(point.x / cell), y = Double(point.y / cell)
                return abs(x - x.rounded()) > 0.01 || abs(y - y.rounded()) > 0.01
            }
            if isOffGrid { cutRooms += 1 }
        }
        #expect(cutRooms > 0, "no room follows the wall")
    }

    @Test("The band around a line is as wide as asked")
    func bandWidth() throws {
        let band = RoomScanLayout.band(around: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)], thickness: 10)
        let bounds = try #require(band.bounds)
        #expect(abs(bounds.minY - -5) < 0.001)
        #expect(abs(bounds.maxX - 105) < 0.001)
        #expect(abs(bounds.maxY - 100) < 0.001)
    }

    @Test("Stairs are a stretch one or two squares wide, not a room", arguments: [3, 4, 5, 6])
    func stairsAreNarrow(_ seed: Int) throws {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .manor
        settings.roomCount = 16
        settings.floors = 2
        settings.seed = UInt64(seed)
        let result = MapGeneratorBuilder.generate(settings)
        let treads = result.plan.furniture.filter { $0.kind == .step }
        #expect(!treads.isEmpty)
        for room in result.plan.rooms where result.picture.stairIds.contains(room.id) {
            let xs = room.outline.map(\.x), ys = room.outline.map(\.y)
            let sides = [(xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0)].sorted()
            // At most two squares of 1.5 m across.
            #expect(sides[0] <= 3.01)
        }
    }
}
