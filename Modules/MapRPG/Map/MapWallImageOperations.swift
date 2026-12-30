// @copyright André Trettin

import CoreGraphics
import Foundation

// The image operations of the wall search (`MapWallSuggester`) on masks: a mask is one `Bool` per pixel, rows from the top.

/// Polygons as masks.
enum MapWallRaster {
    /// The pixels whose centre lies inside `polygon` (even-odd rule).
    static func fill(_ polygon: [CGPoint], width: Int, height: Int) -> [Bool] {
        var mask = [Bool](repeating: false, count: width * height)
        fill(polygon, into: &mask, width: width, height: height)
        return mask
    }

    /// Sets the pixels whose centre lies inside `polygon` in `mask`, and leaves the others as they are. Only the rows of the
    /// polygon are looked at, so many polygons can be drawn into one mask quickly.
    static func fill(_ polygon: [CGPoint], into mask: inout [Bool], width: Int, height: Int) {
        guard polygon.count >= 3, polygon.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              let minY = polygon.map(\.y).min(), let maxY = polygon.map(\.y).max() else { return }
        let first = pixel((minY - 0.5).rounded(.down), in: 0...height)
        let last = pixel((maxY - 0.5).rounded(.up), in: -1...(height - 1))
        guard first <= last else { return }
        for y in first...last {
            let scan = Double(y) + 0.5
            var crossings: [Double] = []
            for index in polygon.indices {
                let a = polygon[index], b = polygon[(index + 1) % polygon.count]
                if (a.y <= scan && b.y > scan) || (b.y <= scan && a.y > scan) {
                    crossings.append(a.x + (scan - a.y) / (b.y - a.y) * (b.x - a.x))
                }
            }
            crossings.sort()
            var pair = 0
            while pair + 1 < crossings.count {
                let from = pixel((crossings[pair] - 0.5).rounded(.up), in: 0...width)
                let to = pixel((crossings[pair + 1] - 0.5).rounded(.up), in: 0...width) - 1
                if from <= to {
                    for x in from...to { mask[y * width + x] = true }
                }
                pair += 2
            }
        }
    }

    /// `value` as a pixel index within `range`. A crafted map holds coordinates that are finite but too large for `Int`.
    private static func pixel(_ value: Double, in range: ClosedRange<Int>) -> Int {
        guard value > Double(range.lowerBound) else { return range.lowerBound }
        return value < Double(range.upperBound) ? Int(value) : range.upperBound
    }

    /// How thick a long thin polygon is: twice its area over its perimeter, which is its width for a rectangle much longer
    /// than wide. Zero for a polygon without area.
    static func thickness(of polygon: [CGPoint]) -> Double {
        guard polygon.count >= 3 else { return 0 }
        var area = 0.0, perimeter = 0.0
        for index in polygon.indices {
            let a = polygon[index], b = polygon[(index + 1) % polygon.count]
            area += a.x * b.y - b.x * a.y
            perimeter += hypot(b.x - a.x, b.y - a.y)
        }
        return perimeter > 0 ? abs(area) / perimeter : 0
    }

    /// The area of a polygon, zero when it has fewer than three points.
    static func area(of polygon: [CGPoint]) -> Double {
        guard polygon.count >= 3 else { return 0 }
        var area = 0.0
        for index in polygon.indices {
            let a = polygon[index], b = polygon[(index + 1) % polygon.count]
            area += a.x * b.y - b.x * a.y
        }
        return abs(area) / 2
    }

    static func centroid(of polygon: [CGPoint]) -> CGPoint {
        guard !polygon.isEmpty else { return .zero }
        let sum = polygon.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / Double(polygon.count), y: sum.y / Double(polygon.count))
    }
}

/// Growing, shrinking and measuring masks.
enum MapWallMorphology {
    /// `mask` grown by one pixel in every direction, diagonals included.
    static func dilate(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        spread(mask, width: width, height: height, outside: false) { $0 || $1 }
    }

    /// `mask` shrunk by one pixel in every direction. The picture's edge does not count as empty.
    static func erode(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        spread(mask, width: width, height: height, outside: true) { $0 && $1 }
    }

    /// A 3 x 3 neighbourhood, as a pass over the rows and one over the columns.
    private static func spread(_ mask: [Bool], width: Int, height: Int, outside: Bool, combine: (Bool, Bool) -> Bool) -> [Bool] {
        var horizontal = mask
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                let left = x > 0 ? mask[index - 1] : outside
                let right = x < width - 1 ? mask[index + 1] : outside
                horizontal[index] = combine(combine(left, mask[index]), right)
            }
        }
        var result = horizontal
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                let above = y > 0 ? horizontal[index - width] : outside
                let below = y < height - 1 ? horizontal[index + width] : outside
                result[index] = combine(combine(above, horizontal[index]), below)
            }
        }
        return result
    }

    /// For every pixel of `mask`, the distance to the nearest pixel outside it, in thirds of a pixel (the 3-4 chamfer
    /// distance: 3 for a step, 4 for a diagonal one). Zero outside `mask`. The edge of the picture is no background.
    static func distanceToBackground(_ mask: [Bool], width: Int, height: Int) -> [Int32] {
        let far: Int32 = 1 << 28
        var distance = mask.map { $0 ? far : 0 }
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                guard distance[index] != 0 else { continue }
                var value = distance[index]
                if x > 0 { value = min(value, distance[index - 1] + 3) }
                if y > 0 {
                    value = min(value, distance[index - width] + 3)
                    if x > 0 { value = min(value, distance[index - width - 1] + 4) }
                    if x < width - 1 { value = min(value, distance[index - width + 1] + 4) }
                }
                distance[index] = value
            }
        }
        for y in stride(from: height - 1, through: 0, by: -1) {
            for x in stride(from: width - 1, through: 0, by: -1) {
                let index = y * width + x
                guard distance[index] != 0 else { continue }
                var value = distance[index]
                if x < width - 1 { value = min(value, distance[index + 1] + 3) }
                if y < height - 1 {
                    value = min(value, distance[index + width] + 3)
                    if x < width - 1 { value = min(value, distance[index + width + 1] + 4) }
                    if x > 0 { value = min(value, distance[index + width - 1] + 4) }
                }
                distance[index] = value
            }
        }
        return distance
    }
}

/// Thinning a shape to a line one pixel wide.
enum MapWallSkeleton {
    /// The skeleton of `mask` by the Zhang-Suen method: the outermost pixels are taken off in turns, from the sides and from
    /// the corners, as long as the shape stays in one piece and keeps its ends.
    static func thinned(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        guard let minX = (0..<mask.count).lazy.filter({ mask[$0] }).map({ $0 % width }).min(),
              let maxX = (0..<mask.count).lazy.filter({ mask[$0] }).map({ $0 % width }).max(),
              let minY = mask.firstIndex(of: true).map({ $0 / width }),
              let maxY = mask.lastIndex(of: true).map({ $0 / width }) else { return mask }
        // The shape's box with a margin of one pixel, so the neighbours of a pixel always exist.
        let boxWidth = maxX - minX + 3, boxHeight = maxY - minY + 3
        var box = [UInt8](repeating: 0, count: boxWidth * boxHeight)
        for y in minY...maxY {
            for x in minX...maxX where mask[y * width + x] {
                box[(y - minY + 1) * boxWidth + (x - minX + 1)] = 1
            }
        }

        var changed = true
        while changed {
            changed = false
            for step in 0..<2 {
                var removable: [Int] = []
                for y in 1..<(boxHeight - 1) {
                    for x in 1..<(boxWidth - 1) {
                        let index = y * boxWidth + x
                        guard box[index] == 1 else { continue }
                        // Clockwise from the pixel above.
                        let p2 = box[index - boxWidth], p3 = box[index - boxWidth + 1], p4 = box[index + 1]
                        let p5 = box[index + boxWidth + 1], p6 = box[index + boxWidth], p7 = box[index + boxWidth - 1]
                        let p8 = box[index - 1], p9 = box[index - boxWidth - 1]
                        let neighbors = Int(p2) + Int(p3) + Int(p4) + Int(p5) + Int(p6) + Int(p7) + Int(p8) + Int(p9)
                        guard neighbors >= 2, neighbors <= 6 else { continue }
                        let ring = [p2, p3, p4, p5, p6, p7, p8, p9, p2]
                        var transitions = 0
                        for position in 0..<8 where ring[position] == 0 && ring[position + 1] == 1 { transitions += 1 }
                        guard transitions == 1 else { continue }
                        if step == 0 {
                            guard p2 * p4 * p6 == 0, p4 * p6 * p8 == 0 else { continue }
                        } else {
                            guard p2 * p4 * p8 == 0, p2 * p6 * p8 == 0 else { continue }
                        }
                        removable.append(index)
                    }
                }
                if !removable.isEmpty {
                    changed = true
                    for index in removable { box[index] = 0 }
                }
            }
        }

        var result = [Bool](repeating: false, count: mask.count)
        for y in minY...maxY {
            for x in minX...maxX where box[(y - minY + 1) * boxWidth + (x - minX + 1)] == 1 {
                result[y * width + x] = true
            }
        }
        return result
    }
}

/// The skeleton of the structure as a tree that grows from the drawn wall, cut into chains.
struct MapWallSkeletonTree {
    /// For each pixel, the steps along the skeleton from the drawn wall; -1 for a pixel that is not on it.
    let distance: [Int]
    /// The pixel indices of every unbranched stretch, each in walking order away from the drawn wall.
    let chains: [[Int]]
    /// The most cut-off pieces of the skeleton that are joined to the rest.
    static let maximumPieces = 150
    /// The most pairs of pixels one step of joining the pieces compares.
    static let maximumComparisons = 4_000_000

    /// - Parameters:
    ///   - roots: The skeleton pixels of the drawn wall. When there are none, the skeleton pixel nearest `fallback` is the root.
    ///   - spurLength: A branch ending in nothing that is shorter than this many pixels is cut off: it comes from the
    ///     ragged edge of the shape, not from a wall.
    /// - Returns: `nil` when the skeleton has no pixel.
    init?(skeleton: [Bool], width: Int, height: Int, roots: [Int], fallback: CGPoint, spurLength: Int) {
        var roots = roots
        if roots.isEmpty {
            let nearest = skeleton.indices.filter { skeleton[$0] }.min { first, second in
                Self.squaredDistance(first, to: fallback, width: width) < Self.squaredDistance(second, to: fallback, width: width)
            }
            guard let nearest else { return nil }
            roots = [nearest]
        }

        // Breadth first from the roots: each pixel gets its distance and the pixel it was reached from.
        var distance = [Int](repeating: -1, count: skeleton.count)
        var parent = [Int](repeating: -1, count: skeleton.count)
        var order = roots
        for root in roots { distance[root] = 0 }
        /// Walks the skeleton from `order[first...]` on, until no pixel is left to reach.
        func spread(from first: Int) {
            var head = first
            while head < order.count {
                let index = order[head]
                head += 1
                let x = index % width, y = index / width
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbor = ny * width + nx
                        guard skeleton[neighbor], distance[neighbor] < 0 else { continue }
                        distance[neighbor] = distance[index] + 1
                        parent[neighbor] = index
                        order.append(neighbor)
                    }
                }
            }
        }
        spread(from: 0)

        // Parts of the skeleton the walk did not reach were cut off from the rest, where the shape was too thick to be a wall.
        // Each is joined to the nearest pixel already reached, the nearest part first, with the gap counted as steps.
        var pieces: [[Int]] = []
        var pieceOf = [Int](repeating: -1, count: skeleton.count)
        for start in skeleton.indices where skeleton[start] && distance[start] < 0 && pieceOf[start] < 0 {
            var piece = [start]
            pieceOf[start] = pieces.count
            var head = 0
            while head < piece.count {
                let x = piece[head] % width, y = piece[head] / width
                head += 1
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbor = ny * width + nx
                        guard skeleton[neighbor], distance[neighbor] < 0, pieceOf[neighbor] < 0 else { continue }
                        pieceOf[neighbor] = pieces.count
                        piece.append(neighbor)
                    }
                }
            }
            pieces.append(piece)
        }
        // A piece shorter than a spur is no wall: it could never make a wall that is long enough. Texture, cracks and grout
        // make hundreds of them in a photo, and comparing every one with every reached pixel takes minutes. Of the others, the
        // longest are kept.
        pieces = Array(pieces.filter { $0.count >= spurLength }.sorted { $0.count > $1.count }.prefix(Self.maximumPieces))
        /// The nearest reached pixel to each piece: (squared gap, the piece's pixel, the reached pixel).
        var nearest = [(gap: Int, piece: Int, reached: Int)?](repeating: nil, count: pieces.count)
        var joined = Set<Int>()
        func consider(reached allReached: ArraySlice<Int>) {
            // Every pixel of the pieces against every newly reached one is a lot when both are many: then only some of the
            // reached pixels are looked at, which makes a gap a few pixels longer at most.
            let pixelCount = pieces.enumerated().reduce(0) { joined.contains($1.offset) ? $0 : $0 + $1.element.count }
            let step = max(1, allReached.count * pixelCount / Self.maximumComparisons)
            let newlyReached = stride(from: allReached.startIndex, to: allReached.endIndex, by: step).map { allReached[$0] }
            for (number, piece) in pieces.enumerated() where !joined.contains(number) {
                for pixel in piece {
                    for reached in newlyReached {
                        let dx = pixel % width - reached % width, dy = pixel / width - reached / width
                        let gap = dx * dx + dy * dy
                        if gap < (nearest[number]?.gap ?? Int.max) { nearest[number] = (gap, pixel, reached) }
                    }
                }
            }
        }
        consider(reached: order[...])
        while joined.count < pieces.count {
            guard let number = nearest.indices.filter({ !joined.contains($0) }).min(by: { (nearest[$0]?.gap ?? Int.max) < (nearest[$1]?.gap ?? Int.max) }),
                  let link = nearest[number] else { break }
            joined.insert(number)
            let first = order.count
            distance[link.piece] = distance[link.reached] + Int(Double(link.gap).squareRoot().rounded(.up))
            order.append(link.piece)
            spread(from: first)
            // The pieces not joined yet may be nearer to what was just reached.
            consider(reached: order[first...])
        }

        var alive = distance.map { $0 >= 0 }
        func childCounts() -> [Int] {
            var counts = [Int](repeating: 0, count: skeleton.count)
            for index in order where alive[index] && parent[index] >= 0 { counts[parent[index]] += 1 }
            return counts
        }

        // A few rounds: cutting a spur can make the one it grew from a spur.
        for _ in 0..<3 {
            let counts = childCounts()
            var removed = false
            for leaf in order where alive[leaf] && counts[leaf] == 0 {
                var branch = [leaf]
                var top = leaf
                while parent[top] >= 0, counts[parent[top]] == 1 {
                    top = parent[top]
                    branch.append(top)
                }
                if parent[top] >= 0, branch.count < spurLength {
                    for index in branch { alive[index] = false }
                    removed = true
                }
            }
            if !removed { break }
        }

        let counts = childCounts()
        var children = [[Int]](repeating: [], count: skeleton.count)
        for index in order where alive[index] && parent[index] >= 0 { children[parent[index]].append(index) }
        var chains: [[Int]] = []
        for start in order where alive[start] && (parent[start] < 0 || counts[parent[start]] != 1) {
            var chain = [start]
            var current = start
            while counts[current] == 1 {
                current = children[current][0]
                chain.append(current)
            }
            chains.append(chain)
        }
        self.distance = distance
        self.chains = chains
    }

    private static func squaredDistance(_ index: Int, to point: CGPoint, width: Int) -> Double {
        let dx = Double(index % width) + 0.5 - point.x
        let dy = Double(index / width) + 0.5 - point.y
        return dx * dx + dy * dy
    }
}

/// Reducing a pixel path to the few corners that keep it within a tolerance of its first shape.
enum MapWallSimplify {
    /// The indices of the points the path keeps, the Douglas-Peucker way: the first and the last, and recursively the point
    /// farthest from the line between two kept ones, as long as it is farther than `epsilon`.
    static func indices(of points: [CGPoint], epsilon: Double) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        var kept: Set<Int> = [0, points.count - 1]
        var ranges = [(0, points.count - 1)]
        while let (first, last) = ranges.popLast() {
            guard last - first > 1 else { continue }
            var farthest = first, farthestDistance = 0.0
            for index in (first + 1)..<last {
                let distance = distance(from: points[index], toLineThrough: points[first], and: points[last])
                if distance > farthestDistance {
                    farthest = index
                    farthestDistance = distance
                }
            }
            if farthestDistance > epsilon {
                kept.insert(farthest)
                ranges.append((first, farthest))
                ranges.append((farthest, last))
            }
        }
        return kept.sorted()
    }

    private static func distance(from point: CGPoint, toLineThrough a: CGPoint, and b: CGPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        return abs(dy * (point.x - a.x) - dx * (point.y - a.y)) / length
    }
}
