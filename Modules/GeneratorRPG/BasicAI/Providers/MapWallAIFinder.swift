// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import FoundationModels

/// One straight piece of wall the model found, in fractions of the picture: (0, 0) is the top left
/// corner, (1, 1) the bottom right corner, whatever the shape of the picture.
public struct MapWallSegment: Sendable, Equatable {
    public var start: CGPoint
    public var end: CGPoint

    public init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
    }
}

/// What the model said about the walls of one map picture.
public struct MapWallAIResult: Sendable, Equatable {
    public var segments: [MapWallSegment]
    /// The model's own words on how the walls are drawn and how the map is laid out. It writes
    /// them before the walls, which gives the walls something to follow; shown while testing.
    public var wallStyle: String
    public var layout: String
}

/// Why the walls could not be found.
public enum MapWallAIError: LocalizedError, Equatable {
    /// Private Cloud Compute cannot be used on this device right now.
    case modelUnavailable
    case generationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .modelUnavailable:
            String(localized: "Private Cloud Compute is not available on this device right now.", bundle: .module)
        case .generationFailed(let details):
            String(localized: "The AI could not find the walls: \(details)", bundle: .module)
        }
    }
}

/// Asks the Private Cloud Compute model to trace the walls of a map picture as straight segments.
///
/// This is a test of how well the cloud model reads a map: the picture leaves the device, so it is
/// only started by an explicit tap on a button. The answer is checked and cleaned in code
/// (`MapWallSegmentCleaner`), because a language model is not exact with coordinates.
@available(anyAppleOS 27.0, *)
@available(tvOS, unavailable)
public struct MapWallAIFinder: Sendable {
    /// The longest edge, in pixels, of the picture to send. The model does not need more to see
    /// the walls, and a larger picture only costs time.
    public static let maximumPixelSize = 1280

    private let instructions: String
    private let prompt: String

    public init() {
        instructions = Self.defaultInstructions
        prompt = Self.defaultPrompt
    }

    /// For tuning the wording in tests and probes.
    init(instructions: String, prompt: String) {
        self.instructions = instructions
        self.prompt = prompt
    }

    /// - Parameter image: the map picture as the map shows it (upright, as wide and high as the map).
    public func findWalls(in image: CGImage) async throws -> MapWallAIResult {
        let model = PrivateCloudComputeLanguageModel()
        guard model.availability == .available else {
            throw MapWallAIError.modelUnavailable
        }
        let session = LanguageModelSession(model: model, instructions: instructions)
        let generation: MapWallAIGeneration
        do {
            let response = try await session.respond(
                generating: MapWallAIGeneration.self,
                options: GenerationOptions(temperature: 0.2)
            ) {
                prompt
                Attachment(image)
            }
            generation = response.content
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MapWallAIError.generationFailed(error.localizedDescription)
        }
        return MapWallAIResult(
            segments: MapWallSegmentCleaner.segments(from: generation.walls.map(\.units)),
            wallStyle: generation.wallStyle,
            layout: generation.layout
        )
    }

    // MARK: - Wording

    /// What a wall is and is not. The prompt names no example map, because a model copies examples.
    static let defaultInstructions = """
    You read top-down maps for tabletop role-playing games (dungeons, buildings, caves, ships, \
    towns) and trace their walls.
    A wall is a solid barrier that cannot be walked through: the line where the floor of a room, a \
    corridor or a cave ends and solid rock, earth or the outside begins, and the line between two \
    rooms. A wall is drawn as a thick dark or light band, as a double outline, as brick or stone \
    texture, or as one single line.
    These are not walls: the printed grid, furniture, pillars, statues, rubble, water, trees, stairs, \
    labels, numbers, the legend, the frame or margin around the map and shadows.
    A door or any other opening is not a wall. A wall ends where the opening begins and starts \
    again on the other side of it.
    Report only what you can see on the picture. Never invent a wall.
    """

    static let defaultPrompt = """
    Trace every wall on this map.

    Coordinates: treat the picture as a square of 1000 by 1000 units, whatever its real shape. \
    x runs from 0 at the left edge to 1000 at the right edge, y runs from 0 at the top edge to \
    1000 at the bottom edge. The middle of the picture is (500, 500).

    How to trace:
    1. Look at the whole map first and find the outer boundary of the mapped area.
    2. Follow the outer boundary and write one segment for each straight stretch, from corner to corner.
    3. Then trace every inner wall, one segment for each straight stretch.
    4. Put a segment on the middle of the wall, not on its edge. A thick wall is one segment, not two.
    5. Where walls meet, the segments share the same corner point.
    6. A long straight wall is one segment. Start a new segment only at a corner, a junction or an opening.
    7. A wall that is not horizontal or vertical, such as a cave wall, is cut into short straight \
    segments that follow it.
    8. Write each wall once. Do not repeat a segment.
    """
}

// MARK: - Generation

@available(anyAppleOS 27.0, *)
@available(tvOS, unavailable)
@Generable
struct MapWallAIGeneration {
    @Guide(description: "One short sentence: how the walls are drawn on this map, for example how thick they are and what color, and whether a grid is printed on it.")
    var wallStyle: String

    @Guide(description: "One short sentence: how many rooms and corridors you can see and where the mapped area lies on the picture.")
    var layout: String

    @Guide(description: "Every wall as a straight segment: the outer boundary first, then the inner walls.", .maximumCount(150))
    var walls: [MapWallAIGenerationSegment]
}

@available(anyAppleOS 27.0, *)
@available(tvOS, unavailable)
@Generable
struct MapWallAIGenerationSegment {
    @Guide(description: "x of the first end, 0 at the left edge to 1000 at the right edge", .range(0...1000))
    var startX: Int
    @Guide(description: "y of the first end, 0 at the top edge to 1000 at the bottom edge", .range(0...1000))
    var startY: Int
    @Guide(description: "x of the second end, 0 at the left edge to 1000 at the right edge", .range(0...1000))
    var endX: Int
    @Guide(description: "y of the second end, 0 at the top edge to 1000 at the bottom edge", .range(0...1000))
    var endY: Int

    var units: MapWallSegmentCleaner.Units {
        MapWallSegmentCleaner.Units(startX: startX, startY: startY, endX: endX, endY: endY)
    }
}

// MARK: - Cleaning

/// The checks of the model's coordinates that the prompt cannot be trusted with: values out of the
/// picture, segments without a length, the same wall twice and corners that miss each other by a
/// few units.
enum MapWallSegmentCleaner {
    struct Units: Equatable, Sendable {
        var startX: Int
        var startY: Int
        var endX: Int
        var endY: Int
    }

    /// The side of the picture, in units.
    static let side = 1000
    /// A segment shorter than this is not a wall.
    static let minimumLength = 5.0
    /// Ends closer than this are one corner.
    static let cornerRadius = 8.0

    static func segments(from units: [Units]) -> [MapWallSegment] {
        var corners: [CGPoint] = []
        var seen = Set<[CGFloat]>()
        var result: [MapWallSegment] = []
        for unit in units {
            let start = clamped(CGPoint(x: unit.startX, y: unit.startY))
            let end = clamped(CGPoint(x: unit.endX, y: unit.endY))
            guard hypot(end.x - start.x, end.y - start.y) >= minimumLength else { continue }
            let snappedStart = snapped(start, to: &corners)
            let snappedEnd = snapped(end, to: &corners)
            guard snappedStart != snappedEnd else { continue }
            // The same wall twice, whichever end comes first.
            let ends = [snappedStart, snappedEnd].sorted { ($0.x, $0.y) < ($1.x, $1.y) }
            let key = [ends[0].x, ends[0].y, ends[1].x, ends[1].y]
            guard seen.insert(key).inserted else { continue }
            result.append(MapWallSegment(
                start: CGPoint(x: snappedStart.x / Double(side), y: snappedStart.y / Double(side)),
                end: CGPoint(x: snappedEnd.x / Double(side), y: snappedEnd.y / Double(side))
            ))
        }
        return result
    }

    private static func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), Double(side)), y: min(max(point.y, 0), Double(side)))
    }

    /// The corner already known within `cornerRadius` of the point, or the point as a new corner.
    private static func snapped(_ point: CGPoint, to corners: inout [CGPoint]) -> CGPoint {
        if let corner = corners.first(where: { hypot($0.x - point.x, $0.y - point.y) <= cornerRadius }) {
            return corner
        }
        corners.append(point)
        return point
    }
}

#endif
