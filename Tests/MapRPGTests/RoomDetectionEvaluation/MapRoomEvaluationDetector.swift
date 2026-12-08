// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation

@testable import MapRPG

/// One way to find the rooms of a map, measured against the rooms the user drew. Every approach
/// takes the map's photo and gives room outlines in map (content) coordinates.
protocol MapRoomEvaluationDetector: Sendable {
    var name: String { get }
    /// Whether it finds the rooms by itself. A detector that needs the user's input (a tap, a
    /// picked wall) is given that input by the evaluation, which reads it off the expected rooms,
    /// so only its overlap and recall mean something, not its precision.
    var isAutomatic: Bool { get }

    /// Why the detector cannot run here (a model that is not installed), or `nil`. The evaluation
    /// skips it instead of scoring a failure.
    func unavailableReason() -> String?

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]]
}

extension MapRoomEvaluationDetector {
    func unavailableReason() -> String? { nil }
}

/// Approach 1: find the walls of the whole photo, then the rooms they enclose.
struct MapWallsToRoomsEvaluationDetector: MapRoomEvaluationDetector {
    let name = "Walls to rooms"
    let isAutomatic = true

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        let detection = await MapRoomDetector.detectWalls(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize)
        return detection.rooms.map(\.polygon)
    }
}

/// Approach 2: the user taps into each room, the fill tool grows the room from there. The
/// evaluation taps the deepest point of every expected room.
struct MapTapFillEvaluationDetector: MapRoomEvaluationDetector {
    let name = "Tap to fill"
    let isAutomatic = false
    var tolerance = 1.0

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        guard let picture = await MapRoomFiller.prepare(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize) else {
            return []
        }
        var rooms: [[CGPoint]] = []
        for tap in MapRoomEvaluationTaps.points(for: map) {
            if let room = await MapRoomFiller.fill(in: picture, at: tap, tolerance: tolerance) {
                rooms.append(room.polygon)
            }
        }
        return rooms
    }
}

/// Approach 3: the user taps on a few walls (and doors), the walls like them are found, then the
/// rooms between the walls. The evaluation taps `tapCount` walls spread over the map and no door,
/// as the expected rooms hold no doors.
struct MapWallSamplesEvaluationDetector: MapRoomEvaluationDetector {
    let tapCount: Int
    var tolerance = 1.0
    let isAutomatic = false

    var name: String { "Pick walls (\(tapCount) taps)" }

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        guard let picture = await MapWallSampleDetector.prepare(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize) else {
            return []
        }
        let samples = MapRoomEvaluationTaps.wallSamples(for: map, in: picture, count: tapCount)
        guard !samples.isEmpty else { return [] }
        let detection = await MapWallSampleDetector.detect(in: picture, samples: samples, tolerance: tolerance)
        return detection.rooms.map(\.polygon)
    }
}

/// Approach 1 of the combinations: the user taps a few walls, then taps into each room. The
/// walls are a barrier the fill does not cross, so it cannot leak through a wall. With
/// `usesColor` the fill also stops where the color changes, without it only the walls limit it.
struct MapWallSamplesFillEvaluationDetector: MapRoomEvaluationDetector {
    let tapCount: Int
    let usesColor: Bool
    let isAutomatic = false

    var name: String { "Pick walls + fill (\(tapCount) taps, \(usesColor ? "walls and color" : "walls only"))" }

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        guard let picture = await MapWallSampleDetector.prepare(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize) else {
            return []
        }
        let samples = MapRoomEvaluationTaps.wallSamples(for: map, in: picture, count: tapCount)
        guard !samples.isEmpty else { return [] }
        let walls = await MapWallSampleDetector.detect(in: picture, samples: samples, tolerance: 1)
        let barrier = MapWallSampleDetector.barrier(of: walls)
        // The fill uses the picture and the color rules of the fill tool; the barrier comes on top.
        // (Both pictures have the same size, so the barrier fits.)
        var fillPicture = picture
        if usesColor {
            guard let smoothed = await MapRoomFiller.prepare(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize),
                  smoothed.width == picture.width, smoothed.height == picture.height else { return [] }
            fillPicture = smoothed
        }
        var rooms: [[CGPoint]] = []
        for tap in MapRoomEvaluationTaps.points(for: map) {
            if let room = await MapRoomFiller.fill(in: fillPicture, at: tap, tolerance: 1, blocked: barrier, ignoresColor: !usesColor) {
                rooms.append(room.polygon)
            }
        }
        return rooms
    }
}

/// Where a user would tap to select each expected room.
enum MapRoomEvaluationTaps {
    /// Walls a user would tap: for rooms spread over the list, the middle of the room's longest
    /// edge, moved to the nearby pixel that differs most from the room's floor, which is where the
    /// wall is. (The rooms are drawn generously, so the edge itself often lies on the floor.)
    static func wallSamples(for map: MapRoomEvaluationMap, in picture: MapFillPicture, count: Int) -> [MapWallSample] {
        let grid = MapRoomGrid(canvasSize: map.canvasSize)
        let scaleX = map.canvasSize.width / CGFloat(picture.width)
        let scaleY = map.canvasSize.height / CGFloat(picture.height)
        let searchRadius = 10
        func pixel(_ point: CGPoint) -> (x: Int, y: Int)? {
            let x = Int(point.x / scaleX), y = Int(point.y / scaleY)
            return x >= 0 && y >= 0 && x < picture.width && y < picture.height ? (x, y) : nil
        }
        func color(_ x: Int, _ y: Int) -> [Int] {
            (0..<3).map { Int(picture.pixels[(y * picture.width + x) * 3 + $0]) }
        }

        let step = max(1, map.rooms.count / max(count, 1))
        var samples: [MapWallSample] = []
        for index in stride(from: 0, to: map.rooms.count, by: step) where samples.count < count {
            let polygon = map.rooms[index].polygon
            guard let floorPoint = grid.mask(of: polygon).deepestPoint(scale: grid.scale),
                  let floorPixel = pixel(floorPoint) else { continue }
            let floor = color(floorPixel.x, floorPixel.y)
            let edges = polygon.indices.map { (polygon[$0], polygon[($0 + 1) % polygon.count]) }
            guard let longest = edges.max(by: { hypot($0.0.x - $0.1.x, $0.0.y - $0.1.y) < hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }),
                  let middle = pixel(CGPoint(x: (longest.0.x + longest.1.x) / 2, y: (longest.0.y + longest.1.y) / 2))
            else { continue }

            var best = middle
            var bestDistance = -1
            for y in max(middle.y - searchRadius, 0)...min(middle.y + searchRadius, picture.height - 1) {
                for x in max(middle.x - searchRadius, 0)...min(middle.x + searchRadius, picture.width - 1) {
                    let distance = zip(color(x, y), floor).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
                    if distance > bestDistance {
                        bestDistance = distance
                        best = (x, y)
                    }
                }
            }
            samples.append(MapWallSample(
                kind: .wall,
                seed: CGPoint(x: (CGFloat(best.x) + 0.5) * scaleX, y: (CGFloat(best.y) + 0.5) * scaleY)
            ))
        }
        return samples
    }

    static func points(for map: MapRoomEvaluationMap) -> [CGPoint] {
        let grid = MapRoomGrid(canvasSize: map.canvasSize)
        return map.rooms.compactMap { grid.mask(of: $0.polygon).deepestPoint(scale: grid.scale) }
    }
}
#endif
