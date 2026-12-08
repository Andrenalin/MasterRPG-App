// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreText
import Foundation
import FoundationModels

@testable import MapRPG

/// What the model answers for a map: the rooms it sees. Every point is in thousandths of the
/// picture's width (x) and height (y), from the top left corner.
@Generable(description: "Every room of a dungeon or building map")
struct MapRoomsAnswer: Sendable {
    @Guide(description: "One entry per room, in reading order from top left to bottom right", .maximumCount(80))
    var rooms: [MapRoomAnswer]
}

@Generable(description: "One room of a map")
struct MapRoomAnswer: Sendable {
    @Guide(description: "The number or name written in or next to the room, or an empty text if there is none")
    var label: String

    @Guide(description: "A point in the middle of the room's floor")
    var center: MapRoomAnswerPoint

    @Guide(
        description: "The corners of the room's floor outline, along the inner side of its walls, going around once; a door counts as wall",
        .minimumCount(4),
        .maximumCount(12)
    )
    var corners: [MapRoomAnswerPoint]
}

@Generable(description: "A point on the picture")
struct MapRoomAnswerPoint: Sendable {
    @Guide(description: "Distance from the left edge, 0 to 1000 (1000 is the right edge)", .range(0...1000))
    var x: Int

    @Guide(description: "Distance from the top edge, 0 to 1000 (1000 is the bottom edge)", .range(0...1000))
    var y: Int
}

/// Whether the on-device model can be asked, for the detectors that need it.
enum MapFoundationModelsAvailability {
    /// Why the model cannot take a map picture, or `nil` when it can.
    static var unavailableReason: String? {
        guard #available(anyAppleOS 27.0, *) else { return "needs OS 27 for images" }
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return "on-device model unavailable: \(model.availability)" }
        return model.capabilities.contains(.vision) ? nil : "the on-device model takes no images"
    }
}

/// Asks the on-device model once per map (and picture variant) and keeps the answer, so the
/// detectors that read the same answer cost one request.
@available(anyAppleOS 27.0, *)
actor MapRoomFoundationModelsAnswers {
    static let shared = MapRoomFoundationModelsAnswers()

    private var answers: [String: MapRoomsAnswer?] = [:]

    static let instructions = """
        You read battle maps of role-playing games: dungeons, buildings and caves drawn from above, \
        with walls, doors, floors and furniture.
        """

    static func prompt(withGrid: Bool) -> String {
        """
        This is a map from a role-playing game. List every room on it.

        Give the position of every point as x and y from 0 to 1000: x is the share of the picture's \
        width from the left edge, y is the share of its height from the top edge. \
        \(withGrid ? "A red grid with a line every 100 units is drawn over the picture, labelled with these numbers, so read the positions from it." : "")

        For each room give its number or name if one is written there, a point in the middle of its \
        floor, and the corners of its floor outline: follow the inner side of its walls once around \
        the room. A door or an archway is part of the wall. Furniture, text and decoration are part \
        of the room's floor. Rooms that share a wall do not overlap. Leave out the area around the \
        building.
        """
    }

    func answer(for map: MapRoomEvaluationMap, withGrid: Bool) async -> MapRoomsAnswer? {
        let key = "\(map.name)|\(withGrid)"
        if let cached = answers[key] { return cached }
        let answer = await request(for: map, withGrid: withGrid)
        answers[key] = .some(answer)
        return answer
    }

    private func request(for map: MapRoomEvaluationMap, withGrid: Bool) async -> MapRoomsAnswer? {
        guard let picture = MapRoomFoundationModelsPicture.make(from: map.image, withGrid: withGrid) else { return nil }
        // The first request after the model was loaded can fail while its assets are still being
        // set up, so a failed request is tried once more.
        for attempt in 1...2 {
            let session = LanguageModelSession(model: .default, instructions: Self.instructions)
            do {
                let response = try await session.respond(
                    generating: MapRoomsAnswer.self,
                    options: GenerationOptions(samplingMode: .greedy)
                ) {
                    Self.prompt(withGrid: withGrid)
                    Attachment(picture)
                }
                return response.content
            } catch {
                print("Foundation Models failed on \(map.name) (grid: \(withGrid), attempt \(attempt)): \(error)")
                try? await Task.sleep(for: .seconds(3))
            }
        }
        return nil
    }
}

/// The map picture as the model gets it: scaled down, optionally with a labelled grid.
enum MapRoomFoundationModelsPicture {
    static let longEdge = 1024

    static func make(from image: CGImage, withGrid: Bool) -> CGImage? {
        let scale = CGFloat(longEdge) / CGFloat(max(image.width, image.height))
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if withGrid {
            drawGrid(in: context, width: width, height: height)
        }
        return context.makeImage()
    }

    /// A line every 100 units, labelled at the edges (0 to 1000 on both axes).
    private static func drawGrid(in context: CGContext, width: Int, height: Int) {
        context.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.55))
        context.setLineWidth(1)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 15, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(red: 1, green: 1, blue: 0, alpha: 1)
        ]
        func label(_ value: Int, at point: CGPoint) {
            let text = CFAttributedStringCreate(nil, "\(value)" as CFString, attributes as CFDictionary)!
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, [])
            // A dark box behind the number keeps it readable on any picture.
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.7))
            context.fill(CGRect(x: point.x - 1, y: point.y - 2, width: bounds.width + 2, height: bounds.height + 4))
            context.textPosition = point
            CTLineDraw(line, context)
        }
        // The context's rows count from the bottom, the labels from the top.
        for step in 0...10 {
            let value = step * 100
            let x = CGFloat(width) * CGFloat(step) / 10
            let y = CGFloat(height) * (1 - CGFloat(step) / 10)
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: CGFloat(height)))
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: CGFloat(width), y: y))
            context.strokePath()
            if step > 0, step < 10 {
                label(value, at: CGPoint(x: x + 2, y: CGFloat(height) - 18))
                label(value, at: CGPoint(x: x + 2, y: 4))
                label(value, at: CGPoint(x: 4, y: y + 2))
                label(value, at: CGPoint(x: CGFloat(width) - 40, y: y + 2))
            }
        }
    }
}

/// Approach 4a: the model gives the outline of every room.
@available(anyAppleOS 27.0, *)
struct MapFoundationModelsOutlinesEvaluationDetector: MapRoomEvaluationDetector {
    let showsGrid: Bool
    let isAutomatic = true

    var name: String { "Foundation Models outlines (\(showsGrid ? "grid" : "no grid"))" }

    func unavailableReason() -> String? { MapFoundationModelsAvailability.unavailableReason }

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        guard let answer = await MapRoomFoundationModelsAnswers.shared.answer(for: map, withGrid: showsGrid) else { return [] }
        return answer.rooms.map { room in room.corners.map { $0.point(in: map.canvasSize) } }
    }
}

/// Approach 4b: the model only says where the rooms are (a point in each), the fill tool finds
/// the outline, as if the user had tapped there.
@available(anyAppleOS 27.0, *)
struct MapFoundationModelsCentersEvaluationDetector: MapRoomEvaluationDetector {
    let isAutomatic = true
    let name = "Foundation Models centers + fill"

    func unavailableReason() -> String? { MapFoundationModelsAvailability.unavailableReason }

    func detect(in map: MapRoomEvaluationMap) async -> [[CGPoint]] {
        guard let answer = await MapRoomFoundationModelsAnswers.shared.answer(for: map, withGrid: true),
              let picture = await MapRoomFiller.prepare(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize)
        else { return [] }
        var rooms: [[CGPoint]] = []
        for room in answer.rooms {
            if let filled = await MapRoomFiller.fill(in: picture, at: room.center.point(in: map.canvasSize), tolerance: 1) {
                rooms.append(filled.polygon)
            }
        }
        return rooms
    }
}

extension MapRoomAnswerPoint {
    /// The point in map (content) coordinates.
    func point(in canvasSize: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(min(max(x, 0), 1000)) / 1000 * canvasSize.width,
            y: CGFloat(min(max(y, 0), 1000)) / 1000 * canvasSize.height
        )
    }
}
#endif
