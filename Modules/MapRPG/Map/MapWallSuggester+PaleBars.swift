// @copyright André Trettin

import CoreGraphics
import Foundation

extension MapWallSuggester {
    /// How far, in spreads of the drawn door's fill, the lightness of a pixel may lie from it and still be the fill.
    static let fillToleranceSpreads: Float = 3
    /// The least spread of the fill's lightness: a flat colour is not told apart below it.
    static let fillMinimumSpread: Float = 3
    /// How far the other two Lab channels of a pixel may lie from the fill.
    static let fillChromaTolerance: (a: Float, b: Float) = (7, 9)
    /// How much lighter or darker than the fill the lines along a door's long sides must be.
    static let fillContrast: Float = 25
    /// Below this lightness a pixel is the dark of a wall.
    static let wallLightness: Float = 30

    /// Finds the doors or windows that are a bar of one flat fill with a line along each long side and a wall at each end,
    /// like a painted door in a wall opening. `openings` cannot find these: a door of three pixels is only
    /// outlines and blur in the smoothed picture, and its pale fill is the colour of the paper and the floor around it, so the
    /// colour matches half the picture. This reads the pixels themselves and asks for the shape instead: the fill of the drawn
    /// door, in a bar about as thick as it, with dark or light lines beside it and a wall behind both ends. Furniture of the same
    /// colour lies in a room, between floor, and has no wall at its ends.
    /// - Parameters:
    ///   - seed: The outline of the door or window the user drew, in bitmap pixels.
    ///   - covered: The outlines of the doors and windows the map has, in bitmap pixels. They are not suggested again.
    /// - Returns: The doors or windows, nearest to `seed` first.
    static func paleOpenings(in bitmap: MapWallBitmap, seed: [CGPoint], covered: [[CGPoint]]) -> [Candidate] {
        let width = bitmap.width, height = bitmap.height
        guard width >= 8, height >= 8, seed.count >= 3,
              let drawn = MapWallGeometry.minimumRectangle(of: seed), drawn.length > 0, drawn.width > 0 else { return [] }
        let seedMask = MapWallRaster.fill(seed, width: width, height: height)
        let seedPixels = seedMask.indices.filter { seedMask[$0] }
        guard seedPixels.count >= 12 else { return [] }

        // The fill is what most of the drawn door's pixels are: the outline of a door has about as many pixels as a thin bar's
        // fill, so the lightness is split in two groups, and the bigger one is the fill when they are clearly apart.
        let fill = dominantPixels(of: seedPixels, in: bitmap)
        let fillLightness = middle(fill.map { bitmap.lightness[$0] })
        let fillA = middle(fill.map { bitmap.green[$0] })
        let fillB = middle(fill.map { bitmap.blue[$0] })
        let spread = max(1.4826 * middle(fill.map { abs(bitmap.lightness[$0] - fillLightness) }), fillMinimumSpread)
        let lightnessLimit = fillToleranceSpreads * spread

        var matching = [Bool](repeating: false, count: width * height)
        for index in matching.indices {
            matching[index] = abs(bitmap.lightness[index] - fillLightness) <= lightnessLimit
                && abs(bitmap.green[index] - fillA) <= fillChromaTolerance.a
                && abs(bitmap.blue[index] - fillB) <= fillChromaTolerance.b
        }

        var coveredMask = seedMask
        for polygon in covered { MapWallRaster.fill(polygon, into: &coveredMask, width: width, height: height) }
        coveredMask = MapWallMorphology.dilate(coveredMask, width: width, height: height)

        let fillArea = Double(fill.count)
        let center = MapWallRaster.centroid(of: seed)
        let sideOffset = max(1.5, drawn.width * 0.25)
        let endReach = max(6, drawn.width * 1.8)
        func isDifferent(_ x: Double, _ y: Double) -> Bool {
            let column = Int(x), row = Int(y)
            guard x >= 0, y >= 0, column < width, row < height else { return false }
            return abs(bitmap.lightness[row * width + column] - fillLightness) > fillContrast
        }
        func isWall(_ x: Double, _ y: Double) -> Bool {
            let column = Int(x), row = Int(y)
            guard x >= 0, y >= 0, column < width, row < height else { return false }
            return bitmap.lightness[row * width + column] < wallLightness
        }

        var found: [Candidate] = []
        for group in MapWallGeometry.components(of: matching, width: width, height: height) {
            guard Double(group.count) >= fillArea * 0.2, Double(group.count) <= fillArea * 4 else { continue }
            guard Double(group.count(where: { coveredMask[$0] })) / Double(group.count) <= maximumOpeningOverlap else { continue }
            let points = group.map { CGPoint(x: Double($0 % width) + 0.5, y: Double($0 / width) + 0.5) }
            guard let bar = MapWallGeometry.minimumRectangle(of: points) else { continue }
            let length = bar.length + 1, thickness = bar.width + 1
            guard Double(group.count) / (length * thickness) >= minimumBarFill, length / thickness >= minimumBarElongation,
                  (0.3...1.8).contains(length / drawn.length), thickness <= drawn.width * 1.5 else { continue }

            let along = bar.direction, across = CGPoint(x: -along.y, y: along.x)
            // A line of another colour along each long side.
            func hasLine(side: Double) -> Bool {
                let steps = max(3, Int(length / 2))
                var different = 0, total = 0
                for step in 0..<steps {
                    let t = ((Double(step) + 0.5) / Double(steps) - 0.5) * length
                    let offset = thickness / 2 + sideOffset
                    let x = bar.center.x + along.x * t + across.x * side * offset
                    let y = bar.center.y + along.y * t + across.y * side * offset
                    total += 1
                    if isDifferent(x, y) { different += 1 }
                }
                return Double(different) / Double(total) >= 0.5
            }
            // The dark of a wall within reach of each end: a door is in an opening between walls.
            func hasWall(end: Double) -> Bool {
                var distance = 0.5
                while distance <= endReach {
                    for lateral in [-0.3, 0, 0.3] {
                        let x = bar.center.x + along.x * end * (length / 2 + distance) + across.x * lateral * thickness
                        let y = bar.center.y + along.y * end * (length / 2 + distance) + across.y * lateral * thickness
                        if isWall(x, y) { return true }
                    }
                    distance += 1
                }
                return false
            }
            guard hasLine(side: 1), hasLine(side: -1), hasWall(end: 1), hasWall(end: -1) else { continue }

            let half = CGPoint(x: along.x * length / 2, y: along.y * length / 2)
            let corners = MapStructureShape.rectangle(
                from: CGPoint(x: bar.center.x - half.x, y: bar.center.y - half.y),
                to: CGPoint(x: bar.center.x + half.x, y: bar.center.y + half.y),
                thickness: max(thickness + 1, drawn.width)
            )
            guard !corners.isEmpty else { continue }
            found.append(Candidate(
                corners: corners,
                distance: Int(hypot(bar.center.x - center.x, bar.center.y - center.y).rounded())
            ))
        }
        found.sort { first, second in
            if first.distance != second.distance { return first.distance < second.distance }
            let a = first.corners[0], b = second.corners[0]
            return a.y != b.y ? a.y < b.y : a.x < b.x
        }
        return Array(found.prefix(maximumCandidates))
    }

    /// How much of its enclosing rectangle a bar must fill.
    private static let minimumBarFill = 0.55
    /// How many times longer than thick a bar is at least.
    private static let minimumBarElongation = 2.0

    /// The pixels of the bigger of two lightness groups of `pixels`, when the groups lie clearly apart (a pale door between dark
    /// outlines); all of `pixels` otherwise.
    private static func dominantPixels(of pixels: [Int], in bitmap: MapWallBitmap) -> [Int] {
        let values = pixels.map { bitmap.lightness[$0] }
        var low = values.min() ?? 0, high = values.max() ?? 0
        var lowGroup: [Int] = [], highGroup: [Int] = []
        for _ in 0..<12 {
            lowGroup = []
            highGroup = []
            for (index, value) in values.enumerated() {
                if abs(value - low) <= abs(value - high) { lowGroup.append(index) } else { highGroup.append(index) }
            }
            if !lowGroup.isEmpty { low = lowGroup.map { values[$0] }.reduce(0, +) / Float(lowGroup.count) }
            if !highGroup.isEmpty { high = highGroup.map { values[$0] }.reduce(0, +) / Float(highGroup.count) }
        }
        guard !lowGroup.isEmpty, !highGroup.isEmpty else { return pixels }
        func deviation(_ group: [Int], _ mean: Float) -> Float {
            (group.map { (values[$0] - mean) * (values[$0] - mean) }.reduce(0, +) / Float(group.count)).squareRoot()
        }
        let apart = abs(high - low) > 2 * max(deviation(lowGroup, low), deviation(highGroup, high), 4)
        guard apart else { return pixels }
        return (lowGroup.count >= highGroup.count ? lowGroup : highGroup).map { pixels[$0] }
    }

    private static func middle(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[values.count / 2]
    }
}
