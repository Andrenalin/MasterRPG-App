// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a landscape takes over from the maps beside it, or from the map it is a detail of.
struct MapLandscapeInheritance: Sendable {
    /// The hexes two maps beside each other share.
    static let sharedHexes = 2

    /// A stored map beside the new one.
    struct Patch: Sendable {
        var terrain: MapTerrain
        /// One bit per sample of `terrain` that lies under water; `nil` for a map that kept no record.
        var water: Data?
        var canvas: CGSize
        /// Where its top left corner lies on the new canvas.
        var origin: CGPoint
        var courses: [MapLandscapeCourse] = []
        var roads: [[CGPoint]] = []

        var rect: CGRect { CGRect(origin: origin, size: canvas) }
    }

    /// Where the map lies, in maps east and south of the first map of the landscape.
    var tileX = 0
    var tileY = 0
    var scaling: MapLandscapeScaling?
    /// The share of the ground under water, instead of the one of the kind of land.
    var waterShare: Double?
    var patches: [Patch] = []
    /// The villages the new map shares with the maps beside it, in its canvas points.
    var settlements: [MapLandscapeSettlement] = []
    /// The rivers and the path of a detail map, instead of its own; `nil` makes its own.
    var courses: [MapLandscapeCourse]?
    var roads: [[CGPoint]]?
    /// Whether the map is a closer look at a hex of another one.
    var isDetail = false
    /// The settlement of that hex, in the canvas points of the new map.
    var detailSettlements: [MapLandscapeSettlement] = []
    /// Whether a detail map has settlements of its own besides.
    var addsOwnSettlements = false

    static let none = MapLandscapeInheritance()

    /// How far the next map lies from this one, east and south.
    static func step(for size: MapLandscapeSize) -> CGSize {
        let hexes = size.hexes
        return CGSize(
            width: Double(hexes.columns - sharedHexes) * MapLandscapeSettings.hexWidth,
            height: Double(hexes.rows - sharedHexes) * 1.5 * MapLandscapeSettings.hexRadius
        )
    }

    func offset(for settings: MapLandscapeSettings) -> CGPoint {
        let step = Self.step(for: settings.size)
        return CGPoint(x: Double(tileX) * step.width, y: Double(tileY) * step.height)
    }

    /// Every map of a landscape draws its own villages, trees and rocks.
    func randomSeed(for settings: MapLandscapeSettings) -> UInt64 {
        let first = settings.seed ^ 0x4C41_4E44
        guard tileX != 0 || tileY != 0 else { return first }
        return first
            &+ UInt64(bitPattern: Int64(tileX)) &* 0x9E37_79B9_7F4A_7C15
            &+ UInt64(bitPattern: Int64(tileY)) &* 0xBF58_476D_1CE4_E5B9
    }
}

extension MapLandscapeBuilder {
    /// Whether a point lies on the ground of a map beside this one, or within `margin` of it.
    func isTakenOver(_ point: CGPoint, margin: Double = 0) -> Bool {
        inheritance.patches.contains { $0.rect.insetBy(dx: -margin, dy: -margin).contains(point) }
    }

    /// The shared strip takes the heights and the water of the stored map exactly, and the ground beyond it goes over from
    /// them to its own within a few hexes.
    mutating func takeOverGround() {
        guard !inheritance.patches.isEmpty else { return }
        let blend = MapLandscapeSettings.hexWidth * 3
        for index in heights.indices {
            let point = raster.point(index)
            var best: (weight: Double, height: Float, isWater: Bool)?
            for patch in inheritance.patches {
                let rect = patch.rect
                let nearest = CGPoint(x: min(max(point.x, rect.minX), rect.maxX), y: min(max(point.y, rect.minY), rect.maxY))
                let distance = hypot(point.x - nearest.x, point.y - nearest.y)
                guard distance < blend else { continue }
                let share = 1 - distance / blend
                let weight = share * share * (3 - 2 * share)
                guard weight > (best?.weight ?? 0) else { continue }
                let x = (nearest.x - patch.origin.x) / patch.canvas.width
                let y = (nearest.y - patch.origin.y) / patch.canvas.height
                let height = Float(patch.terrain.level(x: x, y: y))
                best = (weight, height, Self.isWater(patch, x: x, y: y, height: height, share: settings.kind.waterShare))
            }
            guard let best else { continue }
            let weight = Float(best.weight)
            heights[index] += (best.height - heights[index]) * weight
            let taken: Float = best.isWater ? -0.02 : max(shore[index], 0.005)
            if best.weight >= 1 {
                shore[index] = taken
            } else {
                shore[index] += (taken - shore[index]) * weight
            }
        }
    }

    private static func isWater(_ patch: MapLandscapeInheritance.Patch, x: Double, y: Double, height: Float, share: Double) -> Bool {
        let columns = patch.terrain.columns
        guard let water = patch.water else { return share > 0 && height <= 0.002 }
        let column = Int((min(max(x, 0), 1) * Double(columns - 1)).rounded())
        let row = Int((min(max(y, 0), 1) * Double(patch.terrain.rows - 1)).rounded())
        let index = row * columns + column
        guard index / 8 < water.count else { return false }
        return water[water.startIndex + index / 8] & (1 << (index % 8)) != 0
    }

    /// The rivers of a detail map, or those that go on from the maps beside this one.
    mutating func takeOverCourses() {
        if let replaced = inheritance.courses, settings.hasRivers {
            for course in replaced { add(course) }
        }
        let canvas = CGRect(origin: .zero, size: raster.canvas)
        for patch in inheritance.patches {
            for course in patch.courses {
                let moved = course.points.map { CGPoint(x: $0.x + patch.origin.x, y: $0.y + patch.origin.y) }
                for run in Self.runs(of: moved, inside: canvas) where run.count >= 2 {
                    var points = run.map { moved[$0] }
                    var widths = run.map { $0 < course.widths.count ? course.widths[$0] : (course.widths.last ?? 0) }
                    // Downstream where it leaves the stored map: on, toward the low ground.
                    if let end = points.last, leaves(patch, at: end), shore[sample(at: end)] >= 0 {
                        let more = walk(from: end, heading: heading(of: points.suffix(4)), downhill: true)
                        for point in more {
                            points.append(point)
                            widths.append(widths.last ?? 0)
                            carve(at: point)
                        }
                    }
                    // Upstream where it came in: back toward the high ground, ever smaller.
                    if let start = points.first, leaves(patch, at: start), shore[sample(at: start)] >= 0 {
                        let more = walk(from: start, heading: heading(of: points.prefix(4).reversed()), downhill: false)
                        var width = widths.first ?? 0
                        for point in more {
                            width *= 0.985
                            points.insert(point, at: 0)
                            widths.insert(width, at: 0)
                            carve(at: point)
                        }
                    }
                    courses.append(MapLandscapeCourse(kind: course.kind, points: points, widths: widths))
                    for (point, width) in zip(points, widths) where canvas.contains(point) {
                        markTaken(around: point, radius: width / 2)
                    }
                }
            }
        }
    }

    private mutating func add(_ course: MapLandscapeCourse) {
        let canvas = CGRect(origin: .zero, size: raster.canvas)
        for (point, width) in zip(course.points, course.widths) where canvas.contains(point) {
            carve(at: point)
            markTaken(around: point, radius: width / 2)
        }
        courses.append(course)
    }

    /// Lowers the ground of a bed a little.
    private mutating func carve(at point: CGPoint) {
        guard !isTakenOver(point), CGRect(origin: .zero, size: raster.canvas).contains(point) else { return }
        let index = sample(at: point)
        heights[index] = max(0, heights[index] - 0.015)
    }

    /// The path of a detail map, or the roads that go on from the maps beside this one, then the ways to the new villages.
    mutating func takeOverRoads(_ inherited: [[CGPoint]]) {
        let canvas = CGRect(origin: .zero, size: raster.canvas)
        for road in inherited where road.count >= 2 {
            for point in road where canvas.contains(point) {
                markTaken(around: point, radius: MapLandscapeSettings.hexWidth * 0.15)
            }
            roads.append(road)
        }
    }

    /// Roads and villages of a map beside stored ones.
    mutating func layRoadsBeside(_ places: [CGPoint]) {
        let canvas = CGRect(origin: .zero, size: raster.canvas)
        for patch in inheritance.patches {
            for road in patch.roads {
                let moved = road.map { CGPoint(x: $0.x + patch.origin.x, y: $0.y + patch.origin.y) }
                for run in Self.runs(of: moved, inside: canvas) where run.count >= 2 {
                    let points = run.map { moved[$0] }
                    takeOverRoads([points])
                    for (end, direction) in [(points.last, heading(of: points.suffix(4))), (points.first, heading(of: points.prefix(4).reversed()))] {
                        guard let end, leaves(patch, at: end) else { continue }
                        // To the nearest new village, else straight on to the edge of the map.
                        let village = places.min { hypot($0.x - end.x, $0.y - end.y) < hypot($1.x - end.x, $1.y - end.y) }
                        let reach = max(raster.canvas.width, raster.canvas.height) * 2
                        let onward = CGPoint(
                            x: min(max(end.x + direction.dx * reach, 0), raster.canvas.width),
                            y: min(max(end.y + direction.dy * reach, 0), raster.canvas.height)
                        )
                        addRoad(from: end, to: village ?? onward)
                    }
                }
            }
        }
        // No road leads to a landmark.
        var connected = inheritance.settlements.filter { $0.landmark == nil }.map(\.center)
        for place in places {
            if let nearest = connected.min(by: { hypot($0.x - place.x, $0.y - place.y) < hypot($1.x - place.x, $1.y - place.y) }) {
                addRoad(from: nearest, to: place)
            }
            connected.append(place)
        }
        // A new map of a world has a city of its own where no shared one is on it.
        let needsCity = settings.scale == .world && !inheritance.settlements.contains(where: \.isTown)
        let own = places.enumerated().map { MapLandscapeSettlement(center: $0.element, isTown: needsCity && $0.offset == 0) }
        settlements = inheritance.settlements + own
        // The houses of the shared villages come with the trees of the stored maps.
        for place in own { build(place) }
    }

    /// The trees, rocks and houses of the shared strip are those of the stored map.
    mutating func takeOverScenery() {
        guard !inheritance.patches.isEmpty else { return }
        let canvas = raster.canvas
        let bounds = CGRect(origin: .zero, size: canvas)
        let grown = scenery.filter { !isTakenOver(CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height)) }
        scenery = grown
        var covered: [CGRect] = []
        var shared: [MapTerrainScenery] = []
        for patch in inheritance.patches {
            for item in patch.terrain.scenery {
                let point = CGPoint(x: patch.origin.x + item.x * patch.canvas.width, y: patch.origin.y + item.y * patch.canvas.height)
                guard bounds.contains(point), !covered.contains(where: { $0.contains(point) }) else { continue }
                var moved = item
                moved.x = (point.x / canvas.width * 10_000).rounded() / 10_000
                moved.y = (point.y / canvas.height * 10_000).rounded() / 10_000
                shared.append(moved)
            }
            covered.append(patch.rect)
        }
        let room = max(0, MapTerrain.maximumScenery - shared.count)
        if scenery.count > room { scenery.removeFirst(scenery.count - room) }
        scenery = shared + scenery
    }

    // MARK: - Lines

    private func sample(at point: CGPoint) -> Int {
        let column = Int((min(max(point.x / raster.canvas.width, 0), 1) * Double(raster.columns - 1)).rounded())
        let row = Int((min(max(point.y / raster.canvas.height, 0), 1) * Double(raster.rows - 1)).rounded())
        return row * raster.columns + column
    }

    /// The runs of indices whose points lie inside a rectangle.
    static func runs(of points: [CGPoint], inside rect: CGRect) -> [[Int]] {
        let held = rect.insetBy(dx: -1, dy: -1)
        var runs: [[Int]] = []
        var run: [Int] = []
        for (index, point) in points.enumerated() {
            if held.contains(point) {
                run.append(index)
            } else if !run.isEmpty {
                runs.append(run)
                run = []
            }
        }
        if !run.isEmpty { runs.append(run) }
        return runs
    }

    /// Whether a line ends here only because the stored map does: on its edge, and not on the edge of the new one.
    private func leaves(_ patch: MapLandscapeInheritance.Patch, at point: CGPoint) -> Bool {
        let near = raster.spacing * 2
        let rect = patch.rect
        let onStoredEdge = min(abs(point.x - rect.minX), abs(point.x - rect.maxX), abs(point.y - rect.minY), abs(point.y - rect.maxY)) <= near
        let onNewEdge = min(point.x, point.y, raster.canvas.width - point.x, raster.canvas.height - point.y) <= near
        return onStoredEdge && !onNewEdge
    }

    private func heading(of points: some Collection<CGPoint>) -> CGVector {
        guard let first = points.first, let last = Array(points).last else { return CGVector(dx: 1, dy: 0) }
        let length = hypot(last.x - first.x, last.y - first.y)
        guard length > 0 else { return CGVector(dx: 1, dy: 0) }
        return CGVector(dx: (last.x - first.x) / length, dy: (last.y - first.y) / length)
    }

    /// The way a river takes on from a point, over the new ground, until it leaves the map or reaches water.
    private mutating func walk(from start: CGPoint, heading: CGVector, downhill: Bool) -> [CGPoint] {
        let step = raster.spacing * 2
        let canvas = CGRect(origin: .zero, size: raster.canvas)
        var points: [CGPoint] = []
        var current = start
        var direction = atan2(heading.dy, heading.dx)
        let straight = direction
        for _ in 0..<400 {
            var best: (score: Double, point: CGPoint, angle: Double)?
            for turn in [-0.6, -0.3, 0, 0.3, 0.6] {
                let angle = direction + turn
                let point = CGPoint(x: current.x + cos(angle) * step, y: current.y + sin(angle) * step)
                guard !isTakenOver(point) else { continue }
                let height = Double(heights[sample(at: point)])
                // Onward in the end, so that it does not circle.
                let score = (downhill ? height : -height) + (1 - cos(angle - straight)) * 0.05 + random.double(0...0.015)
                if best == nil || score < best!.score { best = (score, point, angle) }
            }
            guard let best else { break }
            current = best.point
            direction = best.angle
            points.append(current)
            if !canvas.contains(current) || (downhill && shore[sample(at: current)] < 0) { break }
        }
        return points
    }
}
