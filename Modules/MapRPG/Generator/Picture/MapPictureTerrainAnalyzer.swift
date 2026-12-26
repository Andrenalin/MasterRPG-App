// @copyright André Trettin

import CoreGraphics
import Foundation

/// Reads the land out of a drawn map and makes the relief of the 3D table from it, with trees on the drawn woods and
/// houses on the drawn settlements. Only the colours and the roughness of the picture are read, so it works offline and
/// gives the same result every time. The picture itself stays the ground.
///
/// The heights follow from two things a map drawing does: water is flat and low, and mountains and hills are drawn with
/// light and shadow, so their ground is rough where a plain is even.
enum MapPictureTerrainAnalyzer {
    /// The longer side of the picture the analysis reads.
    static let pictureSide = 1_280
    /// The samples of the height grid along its longer side.
    static let gridSide = 192
    /// How high the highest mountain stands, as a fraction of the longer side of the canvas.
    static let relief = 0.07

    /// The terrain of the picture of a map that shows it turned by `degrees`. `nil` when the picture cannot be read.
    @concurrent
    static func terrain(of image: CGImage, degrees: Double) async -> MapTerrain? {
        guard let pixels = MapPicturePixels(image: image, degrees: degrees, maximumSide: pictureSide) else { return nil }
        return terrain(of: pixels)
    }

    static func terrain(of pixels: MapPicturePixels) -> MapTerrain {
        let ground = MapPictureGround(pixels: pixels)
        let settlements = MapPictureSettlements.find(on: ground, pixels: pixels)
        let heights = heights(of: ground, excluding: settlements.taken)
        let (columns, rows, samples) = grid(of: heights)
        var terrain = MapTerrain(
            columns: columns, rows: rows, heights: samples, relief: relief,
            scenery: MapPictureTrees.trees(on: ground, excluding: settlements.taken.combined(with: ground.lettering, max), pixels: pixels),
            buildings: settlements.buildings
        )
        terrain.isFromPicture = true
        return terrain
    }

    /// The height of every pixel, 0...1.
    static func heights(of ground: MapPictureGround, excluding settlements: MapPicturePlane) -> MapPicturePlane {
        // Banks of rivers and coasts, lettering, icons and the trunks and shadows of trees have hard edges, but are no rough
        // ground.
        let banks = ground.water.grown(ground.pixels(5))
        let trees = ground.trees.grown(ground.pixels(8))
        let ink = ground.ink.grown(ground.pixels(5))
        // The white glow of a name reaches farther than its letters.
        let names = ground.lettering.grown(ground.pixels(7))
        var bare = banks
        for index in bare.values.indices {
            let isLeftOut = banks.values[index] > 0 || trees.values[index] > 0 || ink.values[index] > 0
                || names.values[index] > 0 || settlements.values[index] > 0
            bare.values[index] = isLeftOut ? 0 : 1
        }
        // The frame of the picture is an edge, too.
        let frame = ground.pixels(8)
        for y in 0..<ground.height {
            for x in 0..<ground.width where x < frame || y < frame || x >= ground.width - frame || y >= ground.height - frame {
                bare.values[y * ground.width + x] = 0
            }
        }

        // Roughness: how much the lightness varies around a spot, once the thin lines of a hex grid are gone.
        let light = ground.light.withoutThinLines(ground.pixels(1.6))
        let window = ground.pixels(7)
        let mean = light.blurred(window, within: bare)
        let squares = light.map { $0 * $0 }.blurred(window, within: bare)
        let roughness = squares.combined(with: mean) { square, mean in
            smoothstep(6, 27, max(0, square - mean * mean).squareRoot())
        }

        // Woods, names and towns hide the ground: they take the roughness of the bare land around them.
        let spread = roughness.blurred(ground.pixels(14), within: bare, fallback: -1)
        let wide = roughness.blurred(ground.pixels(50), within: bare)
        // Never below 0: the running sums of the blur may miss 0 by a hair, and a power of that is not a number.
        let rough = spread.combined(with: wide) { max(0, $0 < 0 ? $1 : $0) }

        // A range rises toward its middle.
        let inside = rough.map { $0 > 0.42 ? 1 : 0 }.depth()
        let middle = Float(34 * ground.unit)
        var mountains = rough
        for index in mountains.values.indices {
            let depth = min(1, inside.values[index] / middle)
            mountains.values[index] = powf(rough.values[index], 1.5) * (0.6 + 0.55 * depth.squareRoot())
        }

        // The lit and shaded flanks of the drawing give each mountain its own crest.
        let flanks = light.blurred(ground.pixels(3), within: bare, fallback: 0)
        let around = light.blurred(ground.pixels(18), within: bare, fallback: 0)
        for index in mountains.values.indices where bare.values[index] > 0 {
            let crest = min(1, max(0, (flanks.values[index] - around.values[index]) / 45))
            mountains.values[index] += 0.28 * crest * rough.values[index]
        }

        // Land climbs from the shore; water lies at the bottom.
        let shore = ground.water.map { $0 > 0 ? 0 : 1 }.depth()
        let climb = Float(28 * ground.unit)
        var heights = mountains
        for index in heights.values.indices {
            if ground.water.values[index] > 0 {
                heights.values[index] = 0
            } else {
                let ramp = smoothstep(0, climb, shore.values[index])
                heights.values[index] = min(1, ramp * (0.05 + mountains.values[index] * 0.95))
            }
        }
        return heights.blurred(ground.pixels(3)).blurred(ground.pixels(3))
    }

    /// The heights as the bytes of the grid a map keeps.
    private static func grid(of heights: MapPicturePlane) -> (columns: Int, rows: Int, samples: Data) {
        let longer = Double(max(heights.width, heights.height))
        let columns = max(2, Int((Double(heights.width) / longer * Double(gridSide)).rounded()))
        let rows = max(2, Int((Double(heights.height) / longer * Double(gridSide)).rounded()))
        var samples = Data(count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let x = Int((Double(column) / Double(columns - 1) * Double(heights.width - 1)).rounded())
                let y = Int((Double(row) / Double(rows - 1) * Double(heights.height - 1)).rounded())
                samples[row * columns + column] = UInt8((min(max(heights[x, y], 0), 1) * 255).rounded())
            }
        }
        return (columns, rows, samples)
    }

    private static func smoothstep(_ low: Float, _ high: Float, _ value: Float) -> Float {
        let share = min(max((value - low) / (high - low), 0), 1)
        return share * share * (3 - 2 * share)
    }
}
