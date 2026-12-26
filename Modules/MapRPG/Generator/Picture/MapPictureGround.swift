// @copyright André Trettin

import Foundation

/// What each pixel of a drawn map shows, told by its colour: water, the green of trees, the ink of lettering, the roofs
/// of drawn houses and the grey of drawn stone.
struct MapPictureGround: Sendable {
    let width: Int
    let height: Int
    /// Pixels per thousandth of the longer side; every size of the analysis is counted in it.
    let unit: Double
    var water: MapPicturePlane
    var trees: MapPicturePlane
    var lettering: MapPicturePlane
    var roofs: MapPicturePlane
    var stone: MapPicturePlane
    /// The dark outlines and shadows of drawn things; a mountain flank is shaded, but not this dark.
    var ink: MapPicturePlane
    /// How light each pixel is, 0...255.
    var light: MapPicturePlane

    init(pixels: MapPicturePixels) {
        width = pixels.width
        height = pixels.height
        unit = Double(max(pixels.width, pixels.height)) / 1000
        var water = MapPicturePlane(width: width, height: height)
        var trees = water
        var roofs = water
        var stone = water
        var light = water
        var ink = water
        var black = water
        var halo = water
        for index in 0..<(width * height) {
            let red = Int(pixels.bytes[index * 4])
            let green = Int(pixels.bytes[index * 4 + 1])
            let blue = Int(pixels.bytes[index * 4 + 2])
            let high = max(red, green, blue)
            let low = min(red, green, blue)
            let saturation = high > 0 ? Double(high - low) / Double(high) : 0
            let lightness = (red * 299 + green * 587 + blue * 114) / 1000
            light.values[index] = Float(lightness)
            if blue > red + 25, blue > green + 8, saturation > 0.3 {
                water.values[index] = 1
            } else if green * 100 > red * 104, green * 100 > blue * 108, high < 138, saturation > 0.3 {
                trees.values[index] = 1
            } else if red > green + 8, green + 5 > blue, red - blue > 40, saturation > 0.33, high > 75, high < 215 {
                roofs.values[index] = 1
            }
            if saturation < 0.18, lightness > 55, lightness < 170 { stone.values[index] = 1 }
            if lightness < 55, saturation < 0.6 { black.values[index] = 1 }
            if lightness < 66, water.values[index] == 0, trees.values[index] == 0 { ink.values[index] = 1 }
            if lightness > 208, saturation < 0.22 { halo.values[index] = 1 }
        }
        self.water = water
        self.trees = trees
        self.roofs = roofs
        self.stone = stone
        self.light = light
        self.ink = ink
        // Lettering is black ink in a white glow; drawn mountains and trees have no such pair side by side.
        let reach = max(2, Int((3 * unit).rounded()))
        lettering = black.combined(with: halo.grown(reach), *).grown(reach)
    }

    /// A length in thousandths of the longer side, as whole pixels.
    func pixels(_ thousandths: Double) -> Int {
        max(1, Int((thousandths * unit).rounded()))
    }
}
