// @copyright André Trettin

import CoreGraphics
import Foundation

/// Finds the walls that look like a wall the user has drawn: the same colour and the same grain, thin like it, and
/// connected to it. Works on a `MapWallBitmap`, in its pixels; `MapWallSuggestionSearch` converts from and to the canvas.
///
/// How it works:
/// 1. The middle strip of the drawn wall gives the **pattern**: the average colour (Lab lightness, a, b) and grain (the
///    spread of the lightness among a pixel's 8 neighbours). The edges of the outline are left out, because a sloppy
///    outline of a thin wall catches pixels of the floor.
/// 2. Every pixel of the picture is compared with the pattern. What lies within about two and a half spreads of it is
///    **matching**; single odd pixels (the mortar of a brick wall) are closed over.
/// 3. Only what is connected to the drawn wall stays.
/// 4. A wall is thin. Areas much thicker than the drawn wall (a floor of the same colour) are cut out of what is left. A wall
///    that goes on behind such an area is still joined to the drawn wall.
/// 5. The thin shape is thinned to a one pixel line, the **skeleton**, which is walked from the drawn wall outwards. Short
///    spurs are cut off, and every unbranched stretch is split into straight pieces.
/// 6. A piece that lies on a wall the map already has is dropped. The others become rectangles as thick as the drawn wall,
///    nearest to the drawn wall first.
enum MapWallSuggester {
    /// One wall found.
    struct Candidate: Equatable, Sendable {
        /// The four corners of the wall, in bitmap pixels.
        var corners: [CGPoint]
        /// How many pixels of the structure lie between the drawn wall and the start of this one. The lower the number,
        /// the nearer it is.
        var distance: Int
    }

    /// The most walls one search returns.
    static let maximumCandidates = 300
    /// How far, in spreads, a pixel may lie from the pattern and still match.
    static let matchLimit: Float = 2.6
    /// How much thinner the matching shape of a wall is than the wall, in pixels: the pixels at its two edges are mixed with
    /// what lies beside the wall in the smoothed features (`features(of:)`), and do not match.
    static let edgeLoss = 2.0
    /// How far a suggested wall reaches beyond the shape on each side and at each end, in pixels.
    static let bleed = 0.75
    /// When more of the picture matches, the pattern is no wall (a floor, the dark around the rooms).
    static let maximumMatchingShare = 0.35

    /// - Parameters:
    ///   - seed: The outline of the wall the user drew, in bitmap pixels.
    ///   - covered: The outlines of the walls, doors and windows the map has, in bitmap pixels. They are not suggested again.
    /// - Returns: The walls, nearest to `seed` first. Empty when `seed` is too small to tell a pattern, nothing in the picture
    ///   is like it, or all of it is already a wall.
    static func candidates(in bitmap: MapWallBitmap, seed: [CGPoint], covered: [[CGPoint]], features: [Float]? = nil) -> [Candidate] {
        guard let match = matchingPixels(in: bitmap, seed: seed, features: features) else { return [] }
        let width = bitmap.width, height = bitmap.height
        let seedMask = match.seedMask, matching = match.matching, thickness = match.thickness

        // What joins the drawn wall, thick or thin: a wall that goes on behind a block of its colour belongs to it. Only the
        // thin parts can be walls.
        let seedReach = MapWallMorphology.dilate(MapWallMorphology.dilate(seedMask, width: width, height: height), width: width, height: height)
        let joined = connected(to: seedReach, in: matching, width: width, height: height)
        let thin = removingThickAreas(of: joined, width: width, height: height, thickness: thickness)
        guard thin.contains(true) else { return [] }
        let structure = thin

        let skeleton = MapWallSkeleton.thinned(structure, width: width, height: height)
        var coveredMask = seedMask
        for polygon in covered { MapWallRaster.fill(polygon, into: &coveredMask, width: width, height: height) }
        coveredMask = MapWallMorphology.dilate(coveredMask, width: width, height: height)

        let tree = MapWallSkeletonTree(
            skeleton: skeleton,
            width: width,
            height: height,
            roots: skeleton.indices.filter { skeleton[$0] && seedMask[$0] },
            fallback: MapWallRaster.centroid(of: seed),
            spurLength: Int((thickness * 1.2).rounded(.up))
        )
        guard let tree else { return [] }

        let widths = MapWallMorphology.distanceToBackground(structure, width: width, height: height)
        var found: [Candidate] = []
        let minimumLength = max(4, thickness * 1.2)
        for chain in tree.chains {
            for run in uncoveredRuns(of: chain, covered: coveredMask) {
                let points = run.map { index in CGPoint(x: Double(index % width) + 0.5, y: Double(index / width) + 0.5) }
                let vertices = MapWallSimplify.indices(of: points, epsilon: max(1.5, thickness * 0.25))
                for pair in zip(vertices, vertices.dropFirst()) {
                    let start = points[pair.0], end = points[pair.1]
                    let length = hypot(end.x - start.x, end.y - start.y)
                    guard length >= minimumLength else { continue }
                    let direction = CGPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
                    // The wall as the picture has it: how thick it is across the piece, and how far its middle lies from the
                    // skeleton, which can be half a pixel off.
                    var lineStart = start, lineEnd = end
                    var wallThickness = min(max(median(run[pair.0...pair.1].map { Double(widths[$0]) * 2 / 3 }), thickness * 0.75), thickness * 1.35)
                    if let profile = crossSection(of: structure, from: start, to: end, width: width, height: height, limit: thickness * 1.5 + 2) {
                        let shift = CGPoint(x: -direction.y * profile.offset, y: direction.x * profile.offset)
                        lineStart = CGPoint(x: start.x + shift.x, y: start.y + shift.y)
                        lineEnd = CGPoint(x: end.x + shift.x, y: end.y + shift.y)
                        wallThickness = min(max(profile.thickness + Self.edgeLoss, thickness * 0.5), thickness * 1.5)
                    }
                    // A little more on every side, so a piece overlaps what it meets instead of only touching it: no hole is left
                    // by the rounding to pixels.
                    wallThickness += 2 * Self.bleed
                    // The skeleton stops half a thickness short of where a wall ends or turns.
                    let reach = wallThickness / 2 + Self.bleed
                    let corners = MapStructureShape.rectangle(
                        from: CGPoint(x: lineStart.x - direction.x * reach, y: lineStart.y - direction.y * reach),
                        to: CGPoint(x: lineEnd.x + direction.x * reach, y: lineEnd.y + direction.y * reach),
                        thickness: wallThickness
                    )
                    guard !corners.isEmpty else { continue }
                    found.append(Candidate(corners: corners, distance: tree.distance[run[pair.0]]))
                }
            }
        }
        found.sort { first, second in
            if first.distance != second.distance { return first.distance < second.distance }
            // The same distance: the reading order of the start.
            let a = first.corners[0], b = second.corners[0]
            return a.y != b.y ? a.y < b.y : a.x < b.x
        }
        return Array(found.prefix(maximumCandidates))
    }

    /// The pixels that look like the drawn shape, the first two steps of every search.
    struct Match {
        /// The pixels whose colour and grain match the pattern of the drawn shape, closed over single odd pixels.
        var matching: [Bool]
        /// The pixels inside the drawn outline.
        var seedMask: [Bool]
        /// How thick the drawn shape is, in pixels, at least 3.
        var thickness: Double
    }

    /// - Returns: `nil` when `seed` is too small to tell a pattern, or the pattern is so common (a floor) that it tells nothing.
    /// - Parameter features: `features(of: bitmap)`, when the caller has it already: it is the same for every search in one
    ///   picture and takes most of the time of one.
    static func matchingPixels(in bitmap: MapWallBitmap, seed: [CGPoint], features precomputed: [Float]? = nil) -> Match? {
        let width = bitmap.width, height = bitmap.height
        guard width >= 8, height >= 8, seed.count >= 3 else { return nil }
        let seedMask = MapWallRaster.fill(seed, width: width, height: height)
        guard seedMask.count(where: { $0 }) >= 12 else { return nil }
        let thickness = max(3, MapWallRaster.thickness(of: seed))

        let features = precomputed ?? features(of: bitmap)
        guard let pattern = Pattern(bitmap: bitmap, features: features, seedMask: seedMask) else { return nil }

        // The pattern may be so common (a dark floor) that it matches half the picture: look at it closer once.
        var matching = pattern.matches(in: features, limit: matchLimit)
        if share(of: matching) > maximumMatchingShare {
            matching = pattern.matches(in: features, limit: matchLimit * 0.6)
            guard share(of: matching) <= maximumMatchingShare else { return nil }
        }
        // Closing: single odd pixels inside a wall (mortar) do not break it. There is no opening to take specks away: it
        // would also take away a thin wall, and specks that do not touch the drawn wall are left out anyway.
        matching = MapWallMorphology.erode(MapWallMorphology.dilate(matching, width: width, height: height), width: width, height: height)
        return Match(matching: matching, seedMask: seedMask, thickness: thickness)
    }

    // MARK: - Pattern

    /// Per pixel: the mean lightness, a and b of the pixel and its 8 neighbours, and the spread of the lightness among them.
    static func features(of bitmap: MapWallBitmap) -> [Float] {
        let width = bitmap.width, height = bitmap.height
        // The 3 x 3 sums as a pass over the rows and one over the columns: six reads a pixel instead of thirty-six.
        var rowL = [Float](repeating: 0, count: width * height)
        var rowA = rowL, rowB = rowL, rowLL = rowL
        for y in 0..<height {
            for x in 0..<width {
                var sumL: Float = 0, sumA: Float = 0, sumB: Float = 0, sumLL: Float = 0
                for nx in max(0, x - 1)...min(width - 1, x + 1) {
                    let index = y * width + nx
                    let lightness = bitmap.lightness[index]
                    sumL += lightness
                    sumA += bitmap.green[index]
                    sumB += bitmap.blue[index]
                    sumLL += lightness * lightness
                }
                let out = y * width + x
                rowL[out] = sumL
                rowA[out] = sumA
                rowB[out] = sumB
                rowLL[out] = sumLL
            }
        }
        var features = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let rows = max(0, y - 1)...min(height - 1, y + 1)
            for x in 0..<width {
                var sumL: Float = 0, sumA: Float = 0, sumB: Float = 0, sumLL: Float = 0
                for ny in rows {
                    let index = ny * width + x
                    sumL += rowL[index]
                    sumA += rowA[index]
                    sumB += rowB[index]
                    sumLL += rowLL[index]
                }
                let count = Float(rows.count * (min(width - 1, x + 1) - max(0, x - 1) + 1))
                let meanL = sumL / count
                let out = (y * width + x) * 4
                features[out] = meanL
                features[out + 1] = sumA / count
                features[out + 2] = sumB / count
                features[out + 3] = max(0, sumLL / count - meanL * meanL).squareRoot()
            }
        }
        return features
    }

    /// The middle and the width of the colour and grain of the pixels of the drawn wall.
    struct Pattern {
        var mean: [Float]
        var spread: [Float]

        /// The least spread of each feature: pixels of a flat colour are not told apart below it.
        static let spreadFloor: [Float] = [4, 3, 3, 2.5]
        /// How much each feature counts: the grain tells less than the colour.
        static let weights: [Float] = [1, 0.7, 0.7, 0.5]

        /// The share of the outline's greatest inner distance from which on a pixel counts: the middle strip of the outline.
        static let coreShare = 0.4
        /// How far, in spreads, from the middle of the strip a pixel still belongs to the pattern.
        static let trimLimit: Float = 2.5

        init?(bitmap: MapWallBitmap, features: [Float], seedMask: [Bool]) {
            var indices = seedMask.indices.filter { seedMask[$0] }
            guard indices.count >= 12 else { return nil }
            // The outline of a thin wall is sloppy: it catches pixels of the picture next to the wall. The pattern is read
            // in its middle strip, away from the edges.
            let inner = MapWallMorphology.distanceToBackground(seedMask, width: bitmap.width, height: bitmap.height)
            let deepest = Double(indices.map { inner[$0] }.max() ?? 0)
            let core = indices.filter { Double(inner[$0]) >= deepest * Self.coreShare }
            if core.count >= 12 { indices = core }

            // The colour of the wall is the colour most pixels of the strip have, read from the pixels themselves: a thin
            // wall has hardly a pixel whose neighbours are all wall, so the smoothed features of most of the strip are
            // mixed with the floor.
            let channels = [bitmap.lightness, bitmap.green, bitmap.blue]
            var middle = [Float](repeating: 0, count: 3)
            var scale = [Float](repeating: 1, count: 3)
            for channel in 0..<3 {
                let values = indices.map { channels[channel][$0] }
                let center = median(values)
                middle[channel] = center
                scale[channel] = max(1.4826 * median(values.map { abs($0 - center) }), Self.spreadFloor[channel])
            }
            let colorLimit = Self.trimLimit * Self.trimLimit * Self.weights[0..<3].reduce(0, +)
            func colorDistance(_ values: (Int) -> [Float], _ index: Int) -> Float {
                let channelValues = values(index)
                var total: Float = 0
                for channel in 0..<3 {
                    let z = (channelValues[channel] - middle[channel]) / scale[channel]
                    total += Self.weights[channel] * z * z
                }
                return total
            }
            var kept = indices.filter { colorDistance({ [channels[0][$0], channels[1][$0], channels[2][$0]] }, $0) <= colorLimit }
            if kept.count < 8 { kept = indices }
            // The grain is read where the pixel's neighbours are wall too: in the smoothed picture those pixels have the
            // colour of the wall.
            let interior = kept.filter { colorDistance({ [features[$0 * 4], features[$0 * 4 + 1], features[$0 * 4 + 2]] }, $0) <= colorLimit }
            if interior.count >= 8 { kept = interior }
            var mean = [Float](repeating: 0, count: 4)
            var spread = [Float](repeating: 0, count: 4)
            for feature in 0..<4 {
                let values = kept.map { features[$0 * 4 + feature] }
                let average = values.reduce(0, +) / Float(values.count)
                let variance = values.reduce(0) { $0 + ($1 - average) * ($1 - average) } / Float(values.count)
                mean[feature] = average
                spread[feature] = max(variance.squareRoot(), Self.spreadFloor[feature])
            }
            self.mean = mean
            self.spread = spread
        }

        /// The pixels whose features lie within `limit` spreads of the pattern, weighted.
        func matches(in features: [Float], limit: Float) -> [Bool] {
            let weightSum = Self.weights.reduce(0, +)
            let limitSquared = limit * limit * weightSum
            var result = [Bool](repeating: false, count: features.count / 4)
            for index in result.indices {
                var total: Float = 0
                for feature in 0..<4 {
                    let z = (features[index * 4 + feature] - mean[feature]) / spread[feature]
                    total += Self.weights[feature] * z * z
                }
                result[index] = total <= limitSquared
            }
            return result
        }
    }

    private static func share(of mask: [Bool]) -> Double {
        mask.isEmpty ? 0 : Double(mask.count(where: { $0 })) / Double(mask.count)
    }

    // MARK: - Structure

    /// `mask` without the areas much thicker than a wall: the pixels within reach of a thick area's core are taken out, so
    /// a wall that only touches a floor of its colour is left as a wall.
    private static func removingThickAreas(of mask: [Bool], width: Int, height: Int, thickness: Double) -> [Bool] {
        // In thirds of a pixel, the unit of the distance transform.
        let limit = Int32(((thickness + 2) * 3).rounded())
        let distances = MapWallMorphology.distanceToBackground(mask, width: width, height: height)
        let core = distances.map { $0 > limit }
        guard core.contains(true) else { return mask }
        let notCore = core.map { !$0 }
        let reach = MapWallMorphology.distanceToBackground(notCore, width: width, height: height)
        var result = mask
        for index in result.indices where core[index] || reach[index] <= limit {
            result[index] = false
        }
        return result
    }

    /// The parts of `mask` (8-connected) that contain a pixel of `start`.
    private static func connected(to start: [Bool], in mask: [Bool], width: Int, height: Int) -> [Bool] {
        var result = [Bool](repeating: false, count: mask.count)
        var stack: [Int] = []
        for index in mask.indices where mask[index] && start[index] {
            result[index] = true
            stack.append(index)
        }
        while let index = stack.popLast() {
            let x = index % width, y = index / width
            for ny in max(0, y - 1)...min(height - 1, y + 1) {
                for nx in max(0, x - 1)...min(width - 1, x + 1) {
                    let neighbor = ny * width + nx
                    if mask[neighbor], !result[neighbor] {
                        result[neighbor] = true
                        stack.append(neighbor)
                    }
                }
            }
        }
        return result
    }

    /// How thick the shape in `mask` is across the line from `start` to `end`, and how far the middle of the shape lies from
    /// the line (positive towards the left of the direction, as `MapStructureShape.rectangle` has its first side). Measured
    /// at stations along the middle of the line by walking away from it on both sides until the shape ends; a station that
    /// does not end within `limit` (a wall branching off, a block) is left out, and the rest give the median.
    /// - Returns: `nil` when no station is left.
    static func crossSection(
        of mask: [Bool],
        from start: CGPoint,
        to end: CGPoint,
        width: Int,
        height: Int,
        limit: Double
    ) -> (thickness: Double, offset: Double)? {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0 else { return nil }
        let direction = CGPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
        let normal = CGPoint(x: -direction.y, y: direction.x)
        func inside(_ x: Double, _ y: Double) -> Bool {
            let column = Int(x.rounded(.down)), row = Int(y.rounded(.down))
            return column >= 0 && row >= 0 && column < width && row < height && mask[row * width + column]
        }
        /// How far the shape reaches from `origin` in `sign * normal`, `nil` when it does not end within `limit`.
        func reach(from origin: CGPoint, sign: Double) -> Double? {
            let step = 0.25
            var distance = 0.0
            while distance <= limit {
                let probe = distance + step
                guard inside(origin.x + normal.x * sign * probe, origin.y + normal.y * sign * probe) else { return distance }
                distance = probe
            }
            return nil
        }
        let stations = min(24, max(3, Int(length)))
        var thicknesses: [Double] = [], offsets: [Double] = []
        for station in 0..<stations {
            let along = length * (0.15 + 0.7 * (Double(station) + 0.5) / Double(stations))
            let origin = CGPoint(x: start.x + direction.x * along, y: start.y + direction.y * along)
            guard let left = reach(from: origin, sign: 1), let right = reach(from: origin, sign: -1) else { continue }
            thicknesses.append(left + right)
            offsets.append((left - right) / 2)
        }
        guard !thicknesses.isEmpty else { return nil }
        return (median(thicknesses), median(offsets))
    }

    /// The stretches of `chain` (pixel indices, in walking order) that no existing wall covers.
    private static func uncoveredRuns(of chain: [Int], covered: [Bool]) -> [[Int]] {
        var runs: [[Int]] = []
        var current: [Int] = []
        for index in chain {
            if covered[index] {
                if !current.isEmpty { runs.append(current) }
                current = []
            } else {
                current.append(index)
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }
}

// MARK: - Statistics

fileprivate func median<Value: BinaryFloatingPoint>(_ values: [Value]) -> Value {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    let middle = sorted.count / 2
    return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
}
