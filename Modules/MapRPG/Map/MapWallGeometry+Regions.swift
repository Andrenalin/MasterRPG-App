// @copyright André Trettin

import CoreGraphics
import Foundation

// The region operations of the room search (`MapRoomSuggester`): areas of a mask and their outlines.

extension MapWallGeometry {
    /// The 4-connected areas of the set pixels of `mask`: a number per pixel (1, 2, ... in reading order of the first pixel of
    /// each area, 0 for a pixel that is not set) and the pixel count of each area at its number minus one. Areas that touch
    /// only at a corner are apart, so a gap of one pixel between two walls is not a way through.
    static func areas(of mask: [Bool], width: Int, height: Int) -> (labels: [Int32], sizes: [Int]) {
        var labels = [Int32](repeating: 0, count: mask.count)
        var sizes: [Int] = []
        var stack: [Int] = []
        for start in mask.indices where mask[start] && labels[start] == 0 {
            let label = Int32(sizes.count + 1)
            labels[start] = label
            stack.append(start)
            var size = 0
            while let index = stack.popLast() {
                size += 1
                let x = index % width, y = index / width
                if x > 0, mask[index - 1], labels[index - 1] == 0 { labels[index - 1] = label; stack.append(index - 1) }
                if x < width - 1, mask[index + 1], labels[index + 1] == 0 { labels[index + 1] = label; stack.append(index + 1) }
                if y > 0, mask[index - width], labels[index - width] == 0 { labels[index - width] = label; stack.append(index - width) }
                if y < height - 1, mask[index + width], labels[index + width] == 0 { labels[index + width] = label; stack.append(index + width) }
            }
            sizes.append(size)
        }
        return (labels, sizes)
    }

    /// The outer outline of the largest area of `mask`, as the corners of its pixels (a pixel at `(x, y)` spans `x...x+1` and
    /// `y...y+1`), without the points on a straight stretch. Holes are not part of it. Areas that touch only at a corner are
    /// apart. Empty for an empty mask.
    static func outline(of mask: [Bool], width: Int, height: Int) -> [CGPoint] {
        let stride = width + 1
        // The edges of the set pixels with the pixel on their right, one direction each: right along the top, down the right
        // side, left along the bottom, up the left side. A corner of two pixels that touch there has two edges leaving it.
        var first = [Int32](repeating: -1, count: stride * (height + 1))
        var second = first
        func add(from: Int, to: Int) {
            if first[from] < 0 { first[from] = Int32(to) } else { second[from] = Int32(to) }
        }
        func isSet(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height && mask[y * width + x]
        }
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                if !isSet(x, y - 1) { add(from: y * stride + x, to: y * stride + x + 1) }
                if !isSet(x + 1, y) { add(from: y * stride + x + 1, to: (y + 1) * stride + x + 1) }
                if !isSet(x, y + 1) { add(from: (y + 1) * stride + x + 1, to: (y + 1) * stride + x) }
                if !isSet(x - 1, y) { add(from: (y + 1) * stride + x, to: y * stride + x) }
            }
        }

        var best: (points: [CGPoint], area: Double)?
        for startVertex in first.indices where first[startVertex] >= 0 || second[startVertex] >= 0 {
            while first[startVertex] >= 0 || second[startVertex] >= 0 {
                var loop: [Int] = [startVertex]
                var current = startVertex
                var incoming: (dx: Int, dy: Int)?
                while true {
                    let options = [first[current], second[current]].filter { $0 >= 0 }
                    guard !options.isEmpty else { break }
                    // At a corner where two pixels touch, turn right: the loop stays with the pixel it came along.
                    let chosen = options.count == 1 ? options[0] : options.min {
                        turnRank(from: current, to: Int($0), incoming: incoming, stride: stride)
                            < turnRank(from: current, to: Int($1), incoming: incoming, stride: stride)
                    }!
                    if first[current] == chosen { first[current] = -1 } else { second[current] = -1 }
                    let next = Int(chosen)
                    incoming = (next % stride - current % stride, next / stride - current / stride)
                    current = next
                    if current == startVertex { break }
                    loop.append(current)
                }
                guard loop.count >= 4 else { continue }
                let corners = loop.map { CGPoint(x: Double($0 % stride), y: Double($0 / stride)) }
                var area = 0.0
                for index in corners.indices {
                    let a = corners[index], b = corners[(index + 1) % corners.count]
                    area += a.x * b.y - b.x * a.y
                }
                // The outer outline runs with the pixels on its right: a positive area. A hole runs the other way.
                if area > 0, best == nil || area > best!.area { best = (corners, area) }
            }
        }
        guard let best else { return [] }
        return withoutStraightPoints(best.points)
    }

    /// How early a step is taken at a corner with two ways on: right turn, straight on, left turn.
    private static func turnRank(from: Int, to: Int, incoming: (dx: Int, dy: Int)?, stride: Int) -> Int {
        guard let incoming else { return 0 }
        let dx = to % stride - from % stride, dy = to / stride - from / stride
        // With y pointing down, a right turn has a positive cross product of the incoming and the new direction.
        let cross = incoming.dx * dy - incoming.dy * dx
        return cross > 0 ? 0 : (cross == 0 ? 1 : 2)
    }

    /// `loop` without the points whose two neighbours lie on a line through them.
    static func withoutStraightPoints(_ loop: [CGPoint]) -> [CGPoint] {
        guard loop.count > 3 else { return loop }
        var result: [CGPoint] = []
        for index in loop.indices {
            let before = loop[(index + loop.count - 1) % loop.count], point = loop[index], after = loop[(index + 1) % loop.count]
            let cross = (point.x - before.x) * (after.y - point.y) - (point.y - before.y) * (after.x - point.x)
            if cross != 0 { result.append(point) }
        }
        return result
    }

    /// A closed polygon reduced to the corners that keep it within `epsilon` of its shape: Douglas-Peucker on the two halves
    /// between its first point and the one farthest from it.
    static func simplifiedPolygon(_ polygon: [CGPoint], epsilon: Double) -> [CGPoint] {
        guard polygon.count > 3, let anchor = polygon.first else { return polygon }
        var farthest = 1, farthestDistance = 0.0
        for index in polygon.indices {
            let distance = hypot(polygon[index].x - anchor.x, polygon[index].y - anchor.y)
            if distance > farthestDistance {
                farthest = index
                farthestDistance = distance
            }
        }
        let firstHalf = Array(polygon[0...farthest])
        let secondHalf = Array(polygon[farthest...]) + [anchor]
        let firstKept = MapWallSimplify.indices(of: firstHalf, epsilon: epsilon).map { firstHalf[$0] }
        let secondKept = MapWallSimplify.indices(of: secondHalf, epsilon: epsilon).map { secondHalf[$0] }
        return Array(firstKept.dropLast()) + Array(secondKept.dropLast())
    }
}
