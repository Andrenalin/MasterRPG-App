// @copyright André Trettin

import Foundation
import simd

/// One square of the generated map. The ground is a grid of these: x grows to the east, y to the south, like the canvas.
struct MapGeneratorCell: Hashable, Sendable {
    var x: Int
    var y: Int

    func moved(_ side: MapGeneratorSide, by distance: Int = 1) -> MapGeneratorCell {
        MapGeneratorCell(x: x + side.dx * distance, y: y + side.dy * distance)
    }

    /// The eight cells around this one, the cell itself left out.
    var surrounding: [MapGeneratorCell] {
        var result: [MapGeneratorCell] = []
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                result.append(MapGeneratorCell(x: x + dx, y: y + dy))
            }
        }
        return result
    }
}

enum MapGeneratorSide: Int, CaseIterable, Sendable {
    case north, east, south, west

    var dx: Int {
        switch self {
        case .east: 1
        case .west: -1
        case .north, .south: 0
        }
    }

    var dy: Int {
        switch self {
        case .south: 1
        case .north: -1
        case .east, .west: 0
        }
    }

    var opposite: MapGeneratorSide {
        switch self {
        case .north: .south
        case .south: .north
        case .east: .west
        case .west: .east
        }
    }

    /// Whether a wall on this side of a cell runs west to east.
    var isHorizontal: Bool {
        self == .north || self == .south
    }
}

/// A block of cells with square corners.
struct MapGeneratorRect: Equatable, Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    var maxX: Int { x + width }
    var maxY: Int { y + height }

    func contains(_ cell: MapGeneratorCell) -> Bool {
        cell.x >= x && cell.x < maxX && cell.y >= y && cell.y < maxY
    }

    var cells: [MapGeneratorCell] {
        var result: [MapGeneratorCell] = []
        result.reserveCapacity(width * height)
        for row in y..<maxY {
            for column in x..<maxX {
                result.append(MapGeneratorCell(x: column, y: row))
            }
        }
        return result
    }

    var center: (x: Double, y: Double) {
        (Double(x) + Double(width) / 2, Double(y) + Double(height) / 2)
    }
}

/// The unit edge between two neighbouring cells (or a cell and the outside): where a wall, a door or a window can be.
struct MapGeneratorEdge: Hashable, Sendable {
    /// A horizontal edge (x, y) is the top edge of cell (x, y); a vertical edge (x, y) is its left edge.
    var x: Int
    var y: Int
    var isHorizontal: Bool

    init(x: Int, y: Int, isHorizontal: Bool) {
        self.x = x
        self.y = y
        self.isHorizontal = isHorizontal
    }

    /// The edge of `cell` on `side`.
    init(cell: MapGeneratorCell, side: MapGeneratorSide) {
        switch side {
        case .north: self.init(x: cell.x, y: cell.y, isHorizontal: true)
        case .south: self.init(x: cell.x, y: cell.y + 1, isHorizontal: true)
        case .west: self.init(x: cell.x, y: cell.y, isHorizontal: false)
        case .east: self.init(x: cell.x + 1, y: cell.y, isHorizontal: false)
        }
    }

    /// The cell north (or west) of the edge, and the cell south (or east) of it.
    var cells: (first: MapGeneratorCell, second: MapGeneratorCell) {
        isHorizontal
            ? (MapGeneratorCell(x: x, y: y - 1), MapGeneratorCell(x: x, y: y))
            : (MapGeneratorCell(x: x - 1, y: y), MapGeneratorCell(x: x, y: y))
    }

    var start: MapGeneratorCorner { MapGeneratorCorner(x: x, y: y) }
    var end: MapGeneratorCorner { isHorizontal ? MapGeneratorCorner(x: x + 1, y: y) : MapGeneratorCorner(x: x, y: y + 1) }
}

/// A corner of the grid: the point where four cells meet.
struct MapGeneratorCorner: Hashable, Sendable {
    var x: Int
    var y: Int
}

// MARK: - Seeded randomness

/// SplitMix64: the same seed always gives the same map, on every device and every run.
struct MapGeneratorRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        Int.random(in: range, using: &self)
    }

    mutating func double(_ range: ClosedRange<Double>) -> Double {
        Double.random(in: range, using: &self)
    }

    mutating func chance(_ probability: Double) -> Bool {
        guard probability > 0 else { return false }
        return double(0...1) < probability
    }

    mutating func pick<Element>(_ elements: [Element]) -> Element? {
        elements.randomElement(using: &self)
    }

    /// An index chosen with the given weights; `nil` when no weight is positive.
    mutating func weightedIndex(_ weights: [Double]) -> Int? {
        let total = weights.reduce(0) { $0 + max($1, 0) }
        guard total > 0 else { return nil }
        var target = double(0...total)
        for (index, weight) in weights.enumerated() where weight > 0 {
            target -= weight
            if target <= 0 { return index }
        }
        return weights.lastIndex { $0 > 0 }
    }

    /// An id made from the generator, so the same seed gives the same ids.
    mutating func uuid() -> UUID {
        var bytes: [UInt8] = []
        for _ in 0..<2 {
            var value = next()
            for _ in 0..<8 {
                bytes.append(UInt8(truncatingIfNeeded: value))
                value >>= 8
            }
        }
        // Version 4, variant 1: a well-formed random UUID.
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

// MARK: - Outlines of cell sets

enum MapGeneratorOutline {
    /// The loops that bound a set of cells, walking clockwise on screen around the cells (holes counter-clockwise), with the
    /// collinear corners removed. A loop is a list of corners without the closing one.
    static func loops(of cells: some Collection<MapGeneratorCell>) -> [[MapGeneratorCorner]] {
        let set = Set(cells)
        var outgoing: [MapGeneratorCorner: [MapGeneratorCorner]] = [:]
        // Sorted, so the same cells always give the same loops whatever the order of the set.
        for cell in set.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            for side in MapGeneratorSide.allCases where !set.contains(cell.moved(side)) {
                let from: MapGeneratorCorner
                let to: MapGeneratorCorner
                switch side {
                case .north:
                    from = MapGeneratorCorner(x: cell.x, y: cell.y)
                    to = MapGeneratorCorner(x: cell.x + 1, y: cell.y)
                case .east:
                    from = MapGeneratorCorner(x: cell.x + 1, y: cell.y)
                    to = MapGeneratorCorner(x: cell.x + 1, y: cell.y + 1)
                case .south:
                    from = MapGeneratorCorner(x: cell.x + 1, y: cell.y + 1)
                    to = MapGeneratorCorner(x: cell.x, y: cell.y + 1)
                case .west:
                    from = MapGeneratorCorner(x: cell.x, y: cell.y + 1)
                    to = MapGeneratorCorner(x: cell.x, y: cell.y)
                }
                outgoing[from, default: []].append(to)
            }
        }

        var loops: [[MapGeneratorCorner]] = []
        // A stable order: the same cells always give the same loops.
        let starts = outgoing.keys.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        for start in starts {
            while let first = outgoing[start]?.first {
                outgoing[start]?.removeFirst()
                var loop = [start]
                var previous = start
                var current = first
                while current != start {
                    loop.append(current)
                    guard var options = outgoing[current], !options.isEmpty else { break }
                    var chosen = 0
                    if options.count > 1 {
                        // Two loops touch at this corner: turn right, which keeps them apart.
                        let incomingX = current.x - previous.x
                        let incomingY = current.y - previous.y
                        var best = Int.min
                        for (index, option) in options.enumerated() {
                            let outX = option.x - current.x
                            let outY = option.y - current.y
                            let turn = incomingX * outY - incomingY * outX
                            if turn > best {
                                best = turn
                                chosen = index
                            }
                        }
                    }
                    let next = options.remove(at: chosen)
                    outgoing[current] = options
                    previous = current
                    current = next
                }
                if loop.count >= 4 { loops.append(withoutCollinearCorners(loop)) }
            }
        }
        return loops
    }

    static func withoutCollinearCorners(_ loop: [MapGeneratorCorner]) -> [MapGeneratorCorner] {
        guard loop.count > 3 else { return loop }
        var result: [MapGeneratorCorner] = []
        for index in loop.indices {
            let previous = loop[(index + loop.count - 1) % loop.count]
            let current = loop[index]
            let next = loop[(index + 1) % loop.count]
            let cross = (current.x - previous.x) * (next.y - current.y) - (current.y - previous.y) * (next.x - current.x)
            if cross != 0 { result.append(current) }
        }
        return result
    }

    /// Twice the area of a loop; negative for the holes the loops of `loops(of:)` give.
    static func doubledArea(_ loop: [MapGeneratorCorner]) -> Int {
        var sum = 0
        for index in loop.indices {
            let current = loop[index]
            let next = loop[(index + 1) % loop.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum
    }

    /// The loop of `cells` that encloses the most area.
    static func largestLoop(of cells: some Collection<MapGeneratorCell>) -> [MapGeneratorCorner] {
        loops(of: cells).max { abs(doubledArea($0)) < abs(doubledArea($1)) } ?? []
    }

    // MARK: Smoothing for caves

    /// A closed polygon with its corners cut twice (Chaikin), then reduced to the corners that matter, so a cave wall that
    /// follows the squares of the grid becomes a few long, slightly bent lines.
    static func smoothed(_ loop: [MapGeneratorCorner], tolerance: Double = 0.22) -> [SIMD2<Double>] {
        var points = loop.map { SIMD2(Double($0.x), Double($0.y)) }
        for _ in 0..<2 {
            var cut: [SIMD2<Double>] = []
            cut.reserveCapacity(points.count * 2)
            for index in points.indices {
                let current = points[index]
                let next = points[(index + 1) % points.count]
                cut.append(current * 0.75 + next * 0.25)
                cut.append(current * 0.25 + next * 0.75)
            }
            points = cut
        }
        return simplified(closed: points, tolerance: tolerance)
    }

    /// Douglas-Peucker on a closed polygon, started at the two points farthest apart.
    static func simplified(closed points: [SIMD2<Double>], tolerance: Double) -> [SIMD2<Double>] {
        guard points.count > 4 else { return points }
        var farthestIndex = 0
        var farthestDistance = -1.0
        for index in points.indices {
            let distance = simd_length_squared(points[index] - points[0])
            if distance > farthestDistance {
                farthestDistance = distance
                farthestIndex = index
            }
        }
        let firstHalf = Array(points[0...farthestIndex])
        let secondHalf = Array(points[farthestIndex...]) + [points[0]]
        let first = simplified(open: firstHalf, tolerance: tolerance)
        let second = simplified(open: secondHalf, tolerance: tolerance)
        return Array(first.dropLast()) + Array(second.dropLast())
    }

    static func simplified(open points: [SIMD2<Double>], tolerance: Double) -> [SIMD2<Double>] {
        guard points.count > 2, let first = points.first, let last = points.last else { return points }
        var farthestIndex = 0
        var farthestDistance = 0.0
        for index in 1..<(points.count - 1) {
            let distance = distance(from: points[index], toSegment: first, last)
            if distance > farthestDistance {
                farthestDistance = distance
                farthestIndex = index
            }
        }
        guard farthestDistance > tolerance else { return [first, last] }
        let left = simplified(open: Array(points[0...farthestIndex]), tolerance: tolerance)
        let right = simplified(open: Array(points[farthestIndex...]), tolerance: tolerance)
        return Array(left.dropLast()) + right
    }

    private static func distance(from point: SIMD2<Double>, toSegment a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let edge = b - a
        let lengthSquared = simd_length_squared(edge)
        guard lengthSquared > 0 else { return simd_length(point - a) }
        let t = max(0, min(1, simd_dot(point - a, edge) / lengthSquared))
        return simd_length(point - (a + edge * t))
    }
}
