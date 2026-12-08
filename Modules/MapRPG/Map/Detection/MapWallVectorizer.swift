// @copyright André Trettin

import CoreGraphics
import Foundation

/// Turns a wall mask into simple polygons: one four-cornered polygon per straight piece of wall.
///
/// The mask is thinned to a one pixel wide skeleton (Zhang and Suen). The skeleton is cut into
/// pieces at its junctions and ends, a short spur that only a rough edge of the wall left is
/// dropped, and every piece is simplified to straight segments (Ramer, Douglas and Peucker). A
/// segment becomes a rectangle as wide as the wall is there (measured with a distance transform of
/// the mask) and as long as the segment, plus half the width at both ends so that the rectangles of
/// two segments overlap at a corner. A rectangle has no hole, which is why a wall that encloses a
/// room is stored as several polygons and not as one ring.
enum MapWallVectorizer {
    /// The most polygons one map gets: the largest ones are kept.
    static let maximumPolygons = 600
    /// The simplified skeleton stays within this fraction of the picture's long edge of the
    /// original: 1/330, about 3 pixels at the analysis size.
    static let simplifyDivisor: CGFloat = 330
    static let minimumSimplifyTolerance: CGFloat = 1.5
    /// A branch of the skeleton that ends free and is shorter than this many wall widths is a spur.
    static let spurWidths: CGFloat = 1.5
    /// A piece that is shorter than this many wall widths and not connected to anything is not a wall.
    static let minimumPieceWidths: CGFloat = 1.5
    /// No polygon is thinner than this many pixels.
    static let minimumWidth: CGFloat = 2

    /// What counts as a straight piece of wall. The fractions are of the picture's long edge.
    struct Settings: Sendable {
        /// A horizontal run of wall shorter than 1/`minimumRunDivisor` (24 pixels at the analysis
        /// size) is no wall piece. The ragged edge of a stone wall breaks into shorter runs.
        var minimumRunDivisor = 170
        /// A wall piece thinner than 1/`minimumThicknessDivisor` (4 pixels) is a line of the
        /// picture, not a wall.
        var minimumThicknessDivisor = 340
        /// A wall piece shorter than 1/`minimumLengthDivisor` (20 pixels) is dropped.
        var minimumLengthDivisor = 85
        /// The ends of the rows of a piece may differ by 1/`edgeToleranceDivisor` (6 pixels).
        var edgeToleranceDivisor = 340
        /// Cut the mask into its largest rectangles one after the other instead of following the
        /// rows.
        var usesLargestRectangles = false
        /// The long edge, in pixels, of the mask the largest rectangles are cut from.
        var rectangleResolution = 512
        /// A rectangle is at least this many pixels thick, at the resolution above.
        var minimumRectangleSide = 2
        /// A rectangle covers at least this many pixels, at the resolution above.
        var minimumRectangleArea = 12

        static let standard = Settings()
    }

    /// A wall piece is at least this many times as long as it is thick.
    static let minimumAspect = 1.5
    /// What the rectangles leave over is only vectorized where a connected piece covers this share
    /// of the picture: a diagonal or curved wall, not the crumbs next to a rectangle.
    static let minimumRemainderShare = 0.001

    /// The walls of a mask as polygons: a rectangle for every straight horizontal or vertical
    /// piece, and for what is left (diagonal and curved walls) the rectangles of its skeleton.
    ///
    /// - Parameters:
    ///   - mask: `true` where there is wall, rows from the top, `width` × `height`.
    ///   - canvasSize: the size of the map's coordinates, which the polygons are in.
    static func polygons(of mask: [Bool], width: Int, height: Int, canvasSize: CGSize, settings: Settings = .standard) -> [[CGPoint]] {
        guard width > 2, height > 2, mask.count == width * height,
              canvasSize.width > 0, canvasSize.height > 0 else { return [] }
        let scaleX = canvasSize.width / CGFloat(width)
        let scaleY = canvasSize.height / CGFloat(height)

        if settings.usesLargestRectangles {
            return largestRectanglePolygons(of: mask, width: width, height: height, canvasSize: canvasSize, settings: settings)
        }
        let pieces = axisAlignedRectangles(of: mask, width: width, height: height, settings: settings)
        var covered = [Bool](repeating: false, count: mask.count)
        for piece in pieces {
            for y in piece.y0..<piece.y1 {
                for x in piece.x0..<piece.x1 { covered[y * width + x] = true }
            }
        }
        let covering = MapRoomDetector.dilate(covered, width: width, height: height, radius: 2)
        var remainder = mask
        for index in remainder.indices where covering[index] { remainder[index] = false }
        remainder = MapRoomDetector.keepingLargeStructures(remainder, width: width, height: height, minimumShare: minimumRemainderShare)

        var rectangles: [(area: CGFloat, corners: [CGPoint])] = pieces.map { piece in
            (
                area: CGFloat(piece.width * piece.height),
                corners: [
                    CGPoint(x: CGFloat(piece.x0) * scaleX, y: CGFloat(piece.y0) * scaleY),
                    CGPoint(x: CGFloat(piece.x1) * scaleX, y: CGFloat(piece.y0) * scaleY),
                    CGPoint(x: CGFloat(piece.x1) * scaleX, y: CGFloat(piece.y1) * scaleY),
                    CGPoint(x: CGFloat(piece.x0) * scaleX, y: CGFloat(piece.y1) * scaleY)
                ]
            )
        }
        if remainder.contains(true) {
            rectangles += skeletonRectangles(of: remainder, width: width, height: height, canvasSize: canvasSize)
        }
        rectangles.sort { $0.area > $1.area }
        return rectangles.prefix(maximumPolygons).map(\.corners)
    }

    // MARK: - Largest rectangles

    /// The walls as the largest rectangles that lie wholly in the mask: the largest is cut out,
    /// then the largest of what is left, and so on until none is big enough. A rectangle follows
    /// a wall however ragged its edges are, a curved wall becomes a staircase of rectangles.
    static func largestRectanglePolygons(
        of mask: [Bool],
        width: Int,
        height: Int,
        canvasSize: CGSize,
        settings: Settings
    ) -> [[CGPoint]] {
        // Each cell of the coarser mask stands for a block of the mask, set when half of it is.
        let factor = max(1, Int((Double(max(width, height)) / Double(max(settings.rectangleResolution, 1))).rounded()))
        let cellsWidth = (width + factor - 1) / factor
        let cellsHeight = (height + factor - 1) / factor
        var cells = [Bool](repeating: false, count: cellsWidth * cellsHeight)
        var counts = [Int32](repeating: 0, count: cellsWidth * cellsHeight)
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                counts[(y / factor) * cellsWidth + x / factor] += 1
            }
        }
        for index in cells.indices {
            cells[index] = Int(counts[index]) * 2 >= factor * factor
        }

        var rectangles: [PixelRectangle] = []
        while rectangles.count < maximumPolygons,
              let rectangle = largestRectangle(in: cells, width: cellsWidth, height: cellsHeight, minimumSide: settings.minimumRectangleSide),
              rectangle.width * rectangle.height >= settings.minimumRectangleArea {
            rectangles.append(rectangle)
            for y in rectangle.y0..<rectangle.y1 {
                for x in rectangle.x0..<rectangle.x1 { cells[y * cellsWidth + x] = false }
            }
        }

        let scaleX = canvasSize.width / CGFloat(width) * CGFloat(factor)
        let scaleY = canvasSize.height / CGFloat(height) * CGFloat(factor)
        return rectangles.map { rectangle in
            [
                CGPoint(x: CGFloat(rectangle.x0) * scaleX, y: CGFloat(rectangle.y0) * scaleY),
                CGPoint(x: CGFloat(rectangle.x1) * scaleX, y: CGFloat(rectangle.y0) * scaleY),
                CGPoint(x: CGFloat(rectangle.x1) * scaleX, y: CGFloat(rectangle.y1) * scaleY),
                CGPoint(x: CGFloat(rectangle.x0) * scaleX, y: CGFloat(rectangle.y1) * scaleY)
            ]
        }
    }

    /// The rectangle of set cells with the largest area that is at least `minimumSide` cells on
    /// both sides, or `nil`. For every row the columns are histograms of the set cells above (and
    /// in) it, and the largest rectangle under a histogram is found with a stack.
    static func largestRectangle(in cells: [Bool], width: Int, height: Int, minimumSide: Int) -> PixelRectangle? {
        var heights = [Int](repeating: 0, count: width)
        var stack: [Int] = []
        stack.reserveCapacity(width + 1)
        var best: PixelRectangle?
        var bestArea = 0
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                heights[x] = cells[row + x] ? heights[x] + 1 : 0
            }
            stack.removeAll(keepingCapacity: true)
            for x in 0...width {
                let current = x < width ? heights[x] : 0
                while let top = stack.last, heights[top] >= current {
                    stack.removeLast()
                    let barHeight = heights[top]
                    let left = (stack.last ?? -1) + 1
                    let barWidth = x - left
                    if barHeight >= minimumSide, barWidth >= minimumSide, barHeight * barWidth > bestArea {
                        bestArea = barHeight * barWidth
                        best = PixelRectangle(x0: left, y0: y + 1 - barHeight, x1: x, y1: y + 1)
                    }
                }
                stack.append(x)
            }
        }
        return best
    }

    // MARK: - Axis-aligned pieces

    /// A rectangle of pixels; `x1` and `y1` are exclusive.
    struct PixelRectangle: Equatable {
        var x0: Int
        var y0: Int
        var x1: Int
        var y1: Int

        var width: Int { x1 - x0 }
        var height: Int { y1 - y0 }
    }

    /// The straight horizontal and vertical pieces of the walls as rectangles: a piece is as long
    /// as the wall runs, as thick as it is there.
    static func axisAlignedRectangles(of mask: [Bool], width: Int, height: Int, settings: Settings = .standard) -> [PixelRectangle] {
        let longEdge = max(width, height)
        let minimumRun = max(6, longEdge / settings.minimumRunDivisor)
        let minimumThickness = max(3, longEdge / settings.minimumThicknessDivisor)
        let minimumLength = max(12, longEdge / settings.minimumLengthDivisor)
        let tolerance = max(2, longEdge / settings.edgeToleranceDivisor)

        let horizontal = horizontalRectangles(
            of: mask, width: width, height: height,
            minimumRun: minimumRun, minimumThickness: minimumThickness, tolerance: tolerance
        ).filter { Double($0.width) >= minimumAspect * Double($0.height) && $0.width >= minimumLength }

        var transposed = [Bool](repeating: false, count: mask.count)
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] { transposed[x * height + y] = true }
        }
        let vertical = horizontalRectangles(
            of: transposed, width: height, height: width,
            minimumRun: minimumRun, minimumThickness: minimumThickness, tolerance: tolerance
        ).map { PixelRectangle(x0: $0.y0, y0: $0.x0, x1: $0.y1, y1: $0.x1) }
            .filter { Double($0.height) >= minimumAspect * Double($0.width) && $0.height >= minimumLength }
        return horizontal + vertical
    }

    /// The rectangles of the horizontal runs: the rows from the top are scanned, a run of at least
    /// `minimumRun` pixels continues the rectangle above it when it begins and ends about where that
    /// began and ended, and a rectangle at least `minimumThickness` rows high is kept.
    static func horizontalRectangles(
        of mask: [Bool],
        width: Int,
        height: Int,
        minimumRun: Int,
        minimumThickness: Int,
        tolerance: Int
    ) -> [PixelRectangle] {
        struct Open {
            let x0: Int
            let x1: Int
            let y0: Int
        }
        var open: [Open] = []
        var finished: [PixelRectangle] = []
        // One row more than the picture, without any wall, closes what is still open.
        for y in 0...height {
            var runs: [(x0: Int, x1: Int)] = []
            if y < height {
                var start = -1
                for x in 0...width {
                    if x < width, mask[y * width + x] {
                        if start < 0 { start = x }
                    } else if start >= 0 {
                        if x - start >= minimumRun { runs.append((start, x)) }
                        start = -1
                    }
                }
            }
            var taken = [Bool](repeating: false, count: runs.count)
            var stillOpen: [Open] = []
            for rectangle in open {
                var continued = false
                for (index, run) in runs.enumerated() where !taken[index]
                    && abs(run.x0 - rectangle.x0) <= tolerance && abs(run.x1 - rectangle.x1) <= tolerance {
                    taken[index] = true
                    continued = true
                    break
                }
                if continued {
                    stillOpen.append(rectangle)
                } else if y - rectangle.y0 >= minimumThickness {
                    finished.append(PixelRectangle(x0: rectangle.x0, y0: rectangle.y0, x1: rectangle.x1, y1: y))
                }
            }
            for (index, run) in runs.enumerated() where !taken[index] {
                stillOpen.append(Open(x0: run.x0, x1: run.x1, y0: y))
            }
            open = stillOpen
        }
        return finished
    }

    // MARK: - Skeleton pieces

    /// The rectangles of the skeleton of `mask`, as `polygons` returns them, with their area.
    static func skeletonRectangles(
        of mask: [Bool],
        width: Int,
        height: Int,
        canvasSize: CGSize
    ) -> [(area: CGFloat, corners: [CGPoint])] {
        let paddedWidth = width + 2
        let paddedHeight = height + 2
        var grid = [UInt8](repeating: 0, count: paddedWidth * paddedHeight)
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                grid[(y + 1) * paddedWidth + x + 1] = 1
            }
        }

        let distances = distanceTransform(grid, width: paddedWidth, height: paddedHeight)
        var skeleton = grid
        thin(&skeleton, width: paddedWidth, height: paddedHeight)
        removeStaircases(&skeleton, width: paddedWidth, height: paddedHeight)

        let paths = tracePaths(in: skeleton, width: paddedWidth, height: paddedHeight)
        let tolerance = max(minimumSimplifyTolerance, CGFloat(max(width, height)) / simplifyDivisor)
        let scaleX = canvasSize.width / CGFloat(width)
        let scaleY = canvasSize.height / CGFloat(height)

        var rectangles: [(area: CGFloat, corners: [CGPoint])] = []
        for path in paths {
            let thickness = path.indices.map { index -> CGFloat in
                // A distance of 3 per pixel to the nearest background pixel; at the skeleton that
                // is half the wall's width, less half a pixel.
                max(1, CGFloat(distances[path.pixels[index]]) / 3 - 0.5) * 2
            }
            let meanThickness = thickness.reduce(0, +) / CGFloat(max(thickness.count, 1))
            if path.isSpur(spurWidths * meanThickness) || path.isIsolatedAndShort(minimumPieceWidths * meanThickness) {
                continue
            }

            let points = path.pixels.map { index in
                CGPoint(x: CGFloat(index % paddedWidth - 1) + 0.5, y: CGFloat(index / paddedWidth - 1) + 0.5)
            }
            let kept = simplified(points, tolerance: tolerance)
            for pair in zip(kept, kept.dropFirst()) {
                let start = points[pair.0]
                let end = points[pair.1]
                let length = hypot(end.x - start.x, end.y - start.y)
                guard length >= 1 else { continue }
                let range = pair.0...pair.1
                let wallWidth = max(minimumWidth, thickness[range].reduce(0, +) / CGFloat(range.count))
                let half = wallWidth / 2
                let direction = CGPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
                let normal = CGPoint(x: -direction.y, y: direction.x)
                let from = CGPoint(x: start.x - direction.x * half, y: start.y - direction.y * half)
                let to = CGPoint(x: end.x + direction.x * half, y: end.y + direction.y * half)
                let corners = [
                    CGPoint(x: from.x + normal.x * half, y: from.y + normal.y * half),
                    CGPoint(x: to.x + normal.x * half, y: to.y + normal.y * half),
                    CGPoint(x: to.x - normal.x * half, y: to.y - normal.y * half),
                    CGPoint(x: from.x - normal.x * half, y: from.y - normal.y * half)
                ]
                rectangles.append((area: (length + wallWidth) * wallWidth, corners: corners))
            }
        }

        return rectangles.map { rectangle in
            (area: rectangle.area, corners: rectangle.corners.map { CGPoint(x: $0.x * scaleX, y: $0.y * scaleY) })
        }
    }

    // MARK: - Distance transform

    /// For each mask pixel the distance to the nearest pixel that is not in the mask, in thirds of
    /// a pixel (the 3-4 chamfer distance: 3 for a step, 4 for a diagonal). 0 outside the mask.
    static func distanceTransform(_ grid: [UInt8], width: Int, height: Int) -> [Int32] {
        let far = Int32.max / 2
        var distance = grid.map { $0 == 0 ? Int32(0) : far }
        for y in 1..<height - 1 {
            for x in 1..<width - 1 {
                let index = y * width + x
                guard distance[index] != 0 else { continue }
                distance[index] = min(
                    distance[index],
                    distance[index - 1] + 3,
                    distance[index - width] + 3,
                    distance[index - width - 1] + 4,
                    distance[index - width + 1] + 4
                )
            }
        }
        for y in stride(from: height - 2, through: 1, by: -1) {
            for x in stride(from: width - 2, through: 1, by: -1) {
                let index = y * width + x
                guard distance[index] != 0 else { continue }
                distance[index] = min(
                    distance[index],
                    distance[index + 1] + 3,
                    distance[index + width] + 3,
                    distance[index + width + 1] + 4,
                    distance[index + width - 1] + 4
                )
            }
        }
        return distance
    }

    // MARK: - Thinning

    /// The eight neighbours, starting above and going around clockwise.
    private static func ring(_ width: Int) -> [Int] {
        [-width, -width + 1, 1, width + 1, width, width - 1, -1, -width - 1]
    }

    /// Zhang and Suen's thinning: the outermost pixels that do not cut the shape apart are removed,
    /// pass by pass, until a one pixel wide skeleton is left. `grid` has a border of one pixel
    /// without mask pixels.
    static func thin(_ grid: inout [UInt8], width: Int, height: Int) {
        var active: [Int] = []
        for index in grid.indices where grid[index] != 0 { active.append(index) }
        var doomed: [Int] = []
        var changed = true
        while changed {
            changed = false
            for pass in 0..<2 {
                doomed.removeAll(keepingCapacity: true)
                for index in active {
                    let p2 = grid[index - width], p3 = grid[index - width + 1], p4 = grid[index + 1]
                    let p5 = grid[index + width + 1], p6 = grid[index + width], p7 = grid[index + width - 1]
                    let p8 = grid[index - 1], p9 = grid[index - width - 1]
                    let neighbours = Int(p2) + Int(p3) + Int(p4) + Int(p5) + Int(p6) + Int(p7) + Int(p8) + Int(p9)
                    guard neighbours >= 2, neighbours <= 6 else { continue }
                    var transitions = 0
                    if p2 == 0, p3 == 1 { transitions += 1 }
                    if p3 == 0, p4 == 1 { transitions += 1 }
                    if p4 == 0, p5 == 1 { transitions += 1 }
                    if p5 == 0, p6 == 1 { transitions += 1 }
                    if p6 == 0, p7 == 1 { transitions += 1 }
                    if p7 == 0, p8 == 1 { transitions += 1 }
                    if p8 == 0, p9 == 1 { transitions += 1 }
                    if p9 == 0, p2 == 1 { transitions += 1 }
                    guard transitions == 1 else { continue }
                    if pass == 0 {
                        guard p2 * p4 * p6 == 0, p4 * p6 * p8 == 0 else { continue }
                    } else {
                        guard p2 * p4 * p8 == 0, p2 * p6 * p8 == 0 else { continue }
                    }
                    doomed.append(index)
                }
                if !doomed.isEmpty {
                    changed = true
                    for index in doomed { grid[index] = 0 }
                    active.removeAll { grid[$0] == 0 }
                }
            }
        }
    }

    /// Removes the corner pixel of a staircase: a pixel with exactly two neighbours that touch each
    /// other. Without it every bend of the skeleton would count as a junction.
    static func removeStaircases(_ grid: inout [UInt8], width: Int, height: Int) {
        let offsets = ring(width)
        for index in grid.indices where grid[index] != 0 {
            var neighbours: [Int] = []
            for offset in offsets where grid[index + offset] != 0 {
                neighbours.append(index + offset)
                if neighbours.count > 2 { break }
            }
            guard neighbours.count == 2 else { continue }
            let first = neighbours[0], second = neighbours[1]
            let dx = abs(first % width - second % width)
            let dy = abs(first / width - second / width)
            if dx <= 1, dy <= 1 { grid[index] = 0 }
        }
    }

    // MARK: - Paths

    /// A piece of the skeleton from one end or junction to the next: its pixels (indices into the
    /// padded grid) and what the two ends are.
    struct SkeletonPath {
        var pixels: [Int]
        /// Whether the first / last pixel has one neighbour only.
        var startsFree: Bool
        var endsFree: Bool
        /// Whether the first / last pixel is a junction (three or more neighbours).
        var startsAtJunction: Bool
        var endsAtJunction: Bool

        var indices: Range<Int> { pixels.indices }

        func isSpur(_ length: CGFloat) -> Bool {
            let free = startsFree || endsFree
            let junction = startsAtJunction || endsAtJunction
            return free && junction && CGFloat(pixels.count) < length
        }

        func isIsolatedAndShort(_ length: CGFloat) -> Bool {
            !startsAtJunction && !endsAtJunction && CGFloat(pixels.count) < length
        }
    }

    static func tracePaths(in grid: [UInt8], width: Int, height: Int) -> [SkeletonPath] {
        let offsets = ring(width)
        var degree = [UInt8](repeating: 0, count: grid.count)
        var pixels: [Int] = []
        for index in grid.indices where grid[index] != 0 {
            pixels.append(index)
            var count: UInt8 = 0
            for offset in offsets where grid[index + offset] != 0 { count += 1 }
            degree[index] = count
        }

        var visited = [Bool](repeating: false, count: grid.count)
        var usedPairs = Set<Int>()
        var paths: [SkeletonPath] = []

        func path(from pixels: [Int]) -> SkeletonPath {
            let first = degree[pixels[0]], last = degree[pixels[pixels.count - 1]]
            return SkeletonPath(
                pixels: pixels,
                startsFree: first == 1,
                endsFree: last == 1,
                startsAtJunction: first >= 3,
                endsAtJunction: last >= 3
            )
        }

        // From every end and junction along the pixels with two neighbours to the next.
        for node in pixels where degree[node] != 2 && degree[node] != 0 {
            for offset in offsets {
                let neighbour = node + offset
                guard grid[neighbour] != 0 else { continue }
                if degree[neighbour] != 2 {
                    let key = min(node, neighbour) * grid.count + max(node, neighbour)
                    if usedPairs.insert(key).inserted {
                        paths.append(path(from: [node, neighbour]))
                    }
                    continue
                }
                if visited[neighbour] { continue }
                var run = [node]
                var previous = node
                var current = neighbour
                while true {
                    run.append(current)
                    if degree[current] != 2 { break }
                    visited[current] = true
                    var next = -1
                    for step in offsets {
                        let candidate = current + step
                        if candidate != previous, grid[candidate] != 0, degree[candidate] != 2 || !visited[candidate] {
                            next = candidate
                            break
                        }
                    }
                    if next < 0 { break }
                    previous = current
                    current = next
                }
                paths.append(path(from: run))
            }
        }

        // A closed loop has no end or junction: every pixel has two neighbours.
        for start in pixels where degree[start] == 2 && !visited[start] {
            var run = [start]
            visited[start] = true
            var previous = start
            var current = -1
            for offset in offsets where grid[start + offset] != 0 {
                current = start + offset
                break
            }
            while current >= 0, current != start {
                run.append(current)
                visited[current] = true
                var next = -1
                for step in offsets {
                    let candidate = current + step
                    if candidate != previous, grid[candidate] != 0, candidate == start || !visited[candidate] {
                        next = candidate
                        break
                    }
                }
                previous = current
                current = next
            }
            if current == start { run.append(start) }
            paths.append(path(from: run))
        }
        return paths
    }

    // MARK: - Simplification

    /// The indices of the points that keep the polyline within `tolerance`. A closed polyline
    /// (first point equal to the last) is split at the point farthest from its start.
    static func simplified(_ points: [CGPoint], tolerance: CGFloat) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        if points.first == points.last {
            var farthest = 1
            var farthestDistance: CGFloat = -1
            for index in 1..<points.count - 1 {
                let distance = hypot(points[index].x - points[0].x, points[index].y - points[0].y)
                if distance > farthestDistance {
                    farthestDistance = distance
                    farthest = index
                }
            }
            var first = simplified(points, from: 0, to: farthest, tolerance: tolerance)
            let second = simplified(points, from: farthest, to: points.count - 1, tolerance: tolerance)
            first.removeLast()
            return first + second
        }
        return simplified(points, from: 0, to: points.count - 1, tolerance: tolerance)
    }

    private static func simplified(_ points: [CGPoint], from first: Int, to last: Int, tolerance: CGFloat) -> [Int] {
        var kept: Set<Int> = [first, last]
        var stack = [(first, last)]
        while let (low, high) = stack.popLast() {
            guard high - low > 1 else { continue }
            var worst = -1
            var worstDistance = tolerance
            for index in low + 1..<high {
                let distance = distanceFromSegment(points[index], points[low], points[high])
                if distance > worstDistance {
                    worstDistance = distance
                    worst = index
                }
            }
            if worst >= 0 {
                kept.insert(worst)
                stack.append((low, worst))
                stack.append((worst, high))
            }
        }
        return kept.sorted()
    }

    private static func distanceFromSegment(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}
