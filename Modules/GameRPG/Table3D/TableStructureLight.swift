// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG
import simd

/// How bright the walls, doors and furniture are that the players see in the flashlight mode: lit by the pins' lights, dim
/// where they were seen before, and gone where nobody has been. The board's picture is darkened as a whole; faces with a
/// texture of their own are shaded strip by strip instead. Pure, so it is tested on iOS.
struct TableStructureLight: Sendable {
    let lighting: MapLighting
    let memory: MapFlashlight?
    let canvas: CGSize
    /// A meter in map units.
    let meter: CGFloat
    /// Whose night vision and darkvision count; `nil` for every pin of the party.
    var viewers: Set<UUID>? = nil

    /// How bright seen ground is while no light is on it; the board's dim is as dark.
    static let rememberedBrightness = 0.28
    /// How bright what is seen in the dark is.
    static let darkSightBrightness = 0.5

    func brightness(at point: CGPoint) -> Double {
        let remembered = memory?.isExplored(point, canvas: canvas) == true ? Self.rememberedBrightness : 0
        let light = max(lighting.brightness(of: point), remembered)
        guard light < Self.darkSightBrightness, lighting.isSeenInDark(point, by: viewers) else { return light }
        return Self.darkSightBrightness
    }

    /// How warm the light at a point is, from the candles and torches: 0 for none, 1 next to one.
    func warmth(at point: CGPoint) -> Double {
        lighting.warmth(of: point)
    }

    /// Whether any of a structure is seen.
    func isSeen(_ outline: [CGPoint], step: CGFloat) -> Bool {
        brightest(outline, step: step) > 0.001
    }

    /// The most light anywhere on a structure: its outline is looked at every `step` of its length.
    func brightest(_ outline: [CGPoint], step: CGFloat) -> Double {
        guard let last = outline.last, step > 0 else { return 0 }
        var brightest = 0.0
        var previous = last
        for point in outline {
            // Bounded before it is converted: a crafted map can make the step so small that the quotient fits no Int.
            let steps = (hypot(point.x - previous.x, point.y - previous.y) / step).rounded(.up)
            let count = steps < 200 ? max(Int(steps), 1) : 200
            for index in 1...count {
                let share = CGFloat(index) / CGFloat(count)
                let spot = CGPoint(x: previous.x + (point.x - previous.x) * share, y: previous.y + (point.y - previous.y) * share)
                brightest = max(brightest, brightness(at: spot))
            }
            previous = point
        }
        return brightest
    }
}

/// How a strip of a face is lit: how bright, in steps of `levels`, and how warm, in steps of `warmthLevels`.
struct TableStructureShade: Hashable, Sendable {
    let level: Int
    let warmth: Int

    static let levels = 12
    static let warmthLevels = 3

    init(brightness: Double, warmth: Double) {
        level = Int((min(max(brightness, 0), 1) * Double(Self.levels)).rounded())
        self.warmth = level == 0 ? 0 : Int((min(max(warmth, 0), 1) * Double(Self.warmthLevels)).rounded())
    }

    /// The tint of the face's picture: grey as bright as the strip, turned orange-yellow by a candle or torch.
    var tint: SIMD3<Double> {
        let warm = Double(warmth) / Double(Self.warmthLevels)
        return SIMD3(1, 1 - 0.14 * warm, 1 - 0.4 * warm) * (Double(level) / Double(Self.levels))
    }
}

extension TableStructureMesh.Part {
    /// The quads of a part of faces, cut along their length into strips no wider than `stripWidth` and sorted by how each
    /// strip is lit. `shade` is asked for the middle of a strip and the way it faces.
    func shaded<Shade: Hashable>(
        stripWidth: Float, unshaded: Shade, shade: (_ middle: SIMD3<Float>, _ normal: SIMD3<Float>) -> Shade
    ) -> [Shade: TableStructureMesh.Part] {
        var result: [Shade: TableStructureMesh.Part] = [:]
        // Faces are made of quads: four corners (bottom, bottom, top, top) and two triangles.
        guard positions.count % 4 == 0, indices.count == positions.count / 4 * 6, stripWidth > 0 else {
            return [unshaded: self]
        }
        for quad in 0..<(positions.count / 4) {
            let first = quad * 4
            let pattern = indices[(quad * 6)..<(quad * 6 + 6)].map { $0 - UInt32(first) }
            let strips = min(max(Int((simd_distance(positions[first], positions[first + 1]) / stripWidth).rounded(.up)), 1), 256)
            for strip in 0..<strips {
                let from = Float(strip) / Float(strips)
                let to = Float(strip + 1) / Float(strips)
                func cut<Value: SIMD>(_ values: [Value]) -> [Value] where Value.Scalar == Float {
                    let start = values[first]
                    let upper = values[first + 3]
                    let bottom: Value = values[first + 1] - start
                    let top: Value = values[first + 2] - upper
                    let lowFrom: Value = start + bottom * from
                    let lowTo: Value = start + bottom * to
                    let highTo: Value = upper + top * to
                    let highFrom: Value = upper + top * from
                    return [lowFrom, lowTo, highTo, highFrom]
                }
                let corners = cut(positions)
                let middle = corners.reduce(SIMD3<Float>.zero, +) / 4
                let level = shade(middle, normals[first])
                let start = UInt32(result[level]?.positions.count ?? 0)
                result[level, default: .init()].positions.append(contentsOf: corners)
                result[level, default: .init()].normals.append(contentsOf: normals[first..<(first + 4)])
                result[level, default: .init()].coordinates.append(contentsOf: cut(coordinates))
                result[level, default: .init()].indices.append(contentsOf: pattern.map { $0 + start })
            }
        }
        return result
    }
}

#endif
