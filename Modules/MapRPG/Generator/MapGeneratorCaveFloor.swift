// @copyright André Trettin

import CoreGraphics
import Foundation
import simd

/// The floor of a cave as its rooms see it. The wall of a cave follows the smoothed outline of the rock, not the squares of the
/// grid, so a room made of squares would stick out into the rock and leave floor outside of it. A room of a cave is cut to the
/// space inside the wall's middle line instead, plus a hair more, so that no gap shows between the floor and the wall.
enum MapGeneratorCaveFloor {
    /// How far a room reaches past the middle of the wall, in squares: about one pixel of the picture of the map.
    static let overlap = 0.02
    /// How far from its squares a room takes the floor that lies between them and the wall line, in squares. The smoothing
    /// of the wall moves the line by less than half a square.
    static let reach = 0.5

    /// What every room of one floor shares: the smoothed wall, the strip along its middle line and the squares of the floor. They
    /// depend on the whole cave, so they are made once for the floor and not again for each of its rooms.
    struct Context {
        fileprivate let wall: CGPath
        fileprivate let hair: CGPath
        fileprivate let squaresOfFloor: CGPath

        init(floor: MapGeneratorFloor) {
            let wall = MapGeneratorCaveFloor.wallLine(of: floor)
            self.wall = wall
            hair = wall.copy(strokingWithWidth: MapGeneratorCaveFloor.overlap * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 2)
            squaresOfFloor = MapGeneratorCaveFloor.floorSquares(of: floor)
        }
    }

    /// The outline of the room made of `cells`, cut to the space the wall of `floor` encloses, in squares. Falls back to the
    /// outline of the squares when nothing is left to cut.
    static func outline(of cells: some Collection<MapGeneratorCell>, in floor: MapGeneratorFloor) -> [SIMD2<Double>] {
        outline(of: cells, in: Context(floor: floor))
    }

    /// The same for many rooms of one floor: build the `Context` once.
    static func outline(of cells: some Collection<MapGeneratorCell>, in context: Context) -> [SIMD2<Double>] {
        let squares = MapGeneratorOutline.largestLoop(of: cells)
        let fallback = squares.map { SIMD2(Double($0.x), Double($0.y)) }
        guard squares.count >= 3 else { return fallback }
        let wall = context.wall
        let hair = context.hair
        let room = CGMutablePath()
        room.addLines(between: squares.map { CGPoint(x: $0.x, y: $0.y) })
        room.closeSubpath()
        // Inside the wall, and the strip along the wall's middle line that reaches a little past it.
        let inside = room.intersection(wall, using: .evenOdd)
        let strip = room.intersection(hair, using: .winding)
        var cut = inside.union(strip, using: .winding)
        // The wall line is smoothed, so where it bends away from the squares (round a corner of the rock, or where the smoothing
        // cut a stretch short) there is floor between the squares of the room and the line. The room takes the part of it
        // that lies within `reach` of its squares, and the hair past the line there, so that the rooms together cover the
        // floor up to the middle of the wall.
        let nearby = room.union(room.copy(strokingWithWidth: reach * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 2), using: .winding)
        let squaresOfFloor = context.squaresOfFloor
        let between = nearby.intersection(wall, using: .evenOdd).subtracting(squaresOfFloor, using: .evenOdd)
        let betweenHair = nearby.intersection(hair, using: .winding).subtracting(squaresOfFloor, using: .evenOdd)
        cut = cut.union(between, using: .winding).union(betweenHair, using: .winding)
        guard let loop = largestLoop(of: cut) else { return fallback }
        // The same turning direction as the squares, which the rest of the generator expects.
        let isTurningLikeSquares = (MapGeneratorOutline.doubledArea(squares) >= 0) == (doubledArea(loop) >= 0)
        return isTurningLikeSquares ? loop : loop.reversed()
    }

    /// The squares of the whole cave as one path, filled even-odd: the floor before the wall is smoothed.
    private static func floorSquares(of floor: MapGeneratorFloor) -> CGPath {
        let path = CGMutablePath()
        for loop in MapGeneratorOutline.loops(of: floor.owner.keys) {
            guard loop.count >= 3 else { continue }
            path.addLines(between: loop.map { CGPoint(x: $0.x, y: $0.y) })
            path.closeSubpath()
        }
        return path
    }

    /// The smoothed wall outlines of the whole cave: filled it is the floor, stroked it is the wall's middle line.
    private static func wallLine(of floor: MapGeneratorFloor) -> CGPath {
        let path = CGMutablePath()
        for loop in MapGeneratorOutline.loops(of: floor.owner.keys) {
            let points = MapGeneratorOutline.smoothed(loop)
            guard points.count >= 3 else { continue }
            path.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
            path.closeSubpath()
        }
        return path
    }

    /// The corners of the biggest closed piece of `path`, without doubled or collinear points.
    private static func largestLoop(of path: CGPath) -> [SIMD2<Double>]? {
        var loops: [[SIMD2<Double>]] = []
        var current: [SIMD2<Double>] = []
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                if current.count >= 3 { loops.append(current) }
                current = [SIMD2(Double(element.points[0].x), Double(element.points[0].y))]
            case .addLineToPoint:
                current.append(SIMD2(Double(element.points[0].x), Double(element.points[0].y)))
            case .closeSubpath:
                if current.count >= 3 { loops.append(current) }
                current = []
            default:
                // The paths are made of lines only; a curve would be a path from somewhere else.
                break
            }
        }
        if current.count >= 3 { loops.append(current) }
        guard let biggest = loops.max(by: { abs(doubledArea($0)) < abs(doubledArea($1)) }) else { return nil }
        return cleaned(biggest)
    }

    private static func cleaned(_ loop: [SIMD2<Double>]) -> [SIMD2<Double>] {
        var points: [SIMD2<Double>] = []
        for point in loop where points.last.map({ simd_length($0 - point) > 1e-6 }) ?? true {
            points.append(point)
        }
        if points.count > 1, let first = points.first, let last = points.last, simd_length(first - last) <= 1e-6 { points.removeLast() }
        return points.count >= 3 ? points : loop
    }

    private static func doubledArea(_ loop: [SIMD2<Double>]) -> Double {
        var sum = 0.0
        for index in loop.indices {
            let current = loop[index]
            let next = loop[(index + 1) % loop.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum
    }
}
