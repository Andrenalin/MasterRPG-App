// @copyright André Trettin

import Foundation

/// An opaque RGBA8 bitmap the texture scan works on. Plain bytes, so the tile making and the quality rules are pure and
/// testable; `PhotoTexturePixels+CGImage` converts from and to pictures.
struct PhotoTexturePixels: Equatable, Sendable {
    let width: Int
    let height: Int
    /// Four bytes a pixel (red, green, blue, alpha), rows from the top.
    var bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(bytes.count == width * height * 4, "A bitmap needs four bytes per pixel.")
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// A bitmap whose pixel at `(x, y)` is `color(x, y)` (red, green, blue).
    init(width: Int, height: Int, color: (Int, Int) -> (UInt8, UInt8, UInt8)) {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (red, green, blue) = color(x, y)
                let index = (y * width + x) * 4
                bytes[index] = red
                bytes[index + 1] = green
                bytes[index + 2] = blue
            }
        }
        self.init(width: width, height: height, bytes: bytes)
    }

    /// The pixel at `(x, y)` as red, green, blue in 0...1.
    func rgb(_ x: Int, _ y: Int) -> (red: Float, green: Float, blue: Float) {
        let index = (y * width + x) * 4
        return (Float(bytes[index]) / 255, Float(bytes[index + 1]) / 255, Float(bytes[index + 2]) / 255)
    }
}

// MARK: - Seamless tile

/// Makes a piece of a photo repeat without a visible seam.
enum PhotoTextureSeamless {
    /// The share of a window's side that is cross-faded to make the tile seamless.
    static let bandFraction = 0.2

    /// A tile of `pixels` that continues itself at its edges: the last column is followed by the first, the last row by
    /// the first. The `band` columns at the left and the `band` rows at the top are cross-faded with the pixels that
    /// lie beyond the tile's right and bottom edge in `pixels`, so the tile is `band` smaller than `pixels` in both
    /// directions.
    /// - Returns: `nil` when `band` is not positive or leaves less than a pixel of tile.
    static func tile(from pixels: PhotoTexturePixels, band: Int) -> PhotoTexturePixels? {
        guard band > 0, pixels.width > band, pixels.height > band else { return nil }
        let wrapped = fadeHorizontally(pixels, band: band)
        return fadeVertically(wrapped, band: band)
    }

    /// The weight of the pixel itself at `position` pixels into the band: 0 at the tile's edge, where the pixel beyond
    /// the opposite edge is shown instead, and 1 where the band ends.
    static func weight(position: Int, band: Int) -> Float {
        let t = Float(position) / Float(band)
        return t * t * (3 - 2 * t)
    }

    private static func fadeHorizontally(_ source: PhotoTexturePixels, band: Int) -> PhotoTexturePixels {
        let outWidth = source.width - band
        var bytes = [UInt8](repeating: 255, count: outWidth * source.height * 4)
        for y in 0..<source.height {
            for x in 0..<outWidth {
                let out = (y * outWidth + x) * 4
                let near = (y * source.width + x) * 4
                if x >= band {
                    for channel in 0..<3 { bytes[out + channel] = source.bytes[near + channel] }
                } else {
                    let weight = weight(position: x, band: band)
                    let far = (y * source.width + x + outWidth) * 4
                    for channel in 0..<3 {
                        let value = Float(source.bytes[near + channel]) * weight + Float(source.bytes[far + channel]) * (1 - weight)
                        bytes[out + channel] = UInt8(max(0, min(255, value.rounded())))
                    }
                }
            }
        }
        return PhotoTexturePixels(width: outWidth, height: source.height, bytes: bytes)
    }

    private static func fadeVertically(_ source: PhotoTexturePixels, band: Int) -> PhotoTexturePixels {
        let outHeight = source.height - band
        var bytes = [UInt8](repeating: 255, count: source.width * outHeight * 4)
        for y in 0..<outHeight {
            let weight = y >= band ? 1 : weight(position: y, band: band)
            for x in 0..<source.width {
                let out = (y * source.width + x) * 4
                let near = (y * source.width + x) * 4
                if y >= band {
                    for channel in 0..<3 { bytes[out + channel] = source.bytes[near + channel] }
                } else {
                    let far = ((y + outHeight) * source.width + x) * 4
                    for channel in 0..<3 {
                        let value = Float(source.bytes[near + channel]) * weight + Float(source.bytes[far + channel]) * (1 - weight)
                        bytes[out + channel] = UInt8(max(0, min(255, value.rounded())))
                    }
                }
            }
        }
        return PhotoTexturePixels(width: source.width, height: outHeight, bytes: bytes)
    }
}

// MARK: - Quality

/// Decides whether a piece of a photo looks like a surface (the same all over) and not like a scene (an object, an
/// edge, a horizon).
enum PhotoTextureQuality {
    /// The side, in cells, of the grid a piece is compared in.
    static let gridSide = 4
    /// The side, in pixels, a piece is reduced to before it is measured.
    static let sampleSide = 64
    /// A piece whose brightness varies less than this (standard deviation, 0...1) is flat: a blank wall or the sky has
    /// no texture to tile. A stained wood swatch is about 0.03.
    static let minimumContrast: Float = 0.01
    /// A piece scoring less than this is not a uniform surface.
    static let minimumHomogeneity: Float = 0.3
    /// The spread of the cells' average brightness (0...1) that makes a piece no surface at all. Lighting across a
    /// photographed wall is about 0.05, an edge across the piece 0.3 and more.
    static let unevenBrightness: Float = 0.12
    /// The spread of the cells' contrast, relative to its average, that makes a piece no surface at all.
    static let unevenContrast: Float = 1.0

    /// How alike the parts of `pixels` are, 0 (a scene) to 1 (a surface). `0` for a flat piece.
    ///
    /// The piece is reduced to a brightness grid. On a surface the average brightness of the grid's cells is about the
    /// same everywhere (an edge or a shadow makes it differ), and so is the contrast inside a cell (an object has a
    /// busy part and a quiet one). The piece is as uniform as the less uniform of the two.
    static func homogeneity(of pixels: PhotoTexturePixels) -> Float {
        let measure = measure(pixels)
        guard measure.contrast >= minimumContrast else { return 0 }
        let evenMeans = 1 - min(measure.meanSpread / unevenBrightness, 1)
        let evenContrast = 1 - min(measure.contrastSpread / unevenContrast, 1)
        return min(evenMeans, evenContrast)
    }

    /// What `homogeneity(of:)` is made of.
    struct Measure: Equatable {
        /// The standard deviation of the brightness over the piece, 0...1.
        let contrast: Float
        /// The standard deviation of the average brightness of the grid's cells, 0...1: about 0 on a surface, large
        /// across an edge.
        let meanSpread: Float
        /// How far the contrast of the grid's cells spreads, relative to its average: about 0 where every cell is equally busy.
        let contrastSpread: Float
    }

    static func measure(_ pixels: PhotoTexturePixels) -> Measure {
        let sample = brightness(of: pixels, side: sampleSide)
        let count = Float(sample.count)
        let mean = sample.reduce(0, +) / count
        let contrast = (sample.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count).squareRoot()
        guard contrast > 0 else { return Measure(contrast: 0, meanSpread: 0, contrastSpread: 0) }

        let cellSide = sampleSide / gridSide
        var cellMeans: [Float] = []
        var cellContrasts: [Float] = []
        for cellY in 0..<gridSide {
            for cellX in 0..<gridSide {
                var values: [Float] = []
                for y in 0..<cellSide {
                    for x in 0..<cellSide {
                        values.append(sample[(cellY * cellSide + y) * sampleSide + cellX * cellSide + x])
                    }
                }
                let cellMean = values.reduce(0, +) / Float(values.count)
                cellMeans.append(cellMean)
                cellContrasts.append((values.reduce(0) { $0 + ($1 - cellMean) * ($1 - cellMean) } / Float(values.count)).squareRoot())
            }
        }
        // A step in brightness across the piece.
        let meanSpread = standardDeviation(of: cellMeans)
        // Cells of very different contrast: an object in front of a quiet background.
        let contrastMean = cellContrasts.reduce(0, +) / Float(cellContrasts.count)
        let contrastSpread = contrastMean > 0 ? standardDeviation(of: cellContrasts) / contrastMean : 1
        return Measure(contrast: contrast, meanSpread: meanSpread, contrastSpread: contrastSpread)
    }

    static func isSurface(_ pixels: PhotoTexturePixels) -> Bool {
        homogeneity(of: pixels) >= minimumHomogeneity
    }

    /// The brightness of `pixels` (0...1) reduced to a `side` x `side` grid by averaging the pixels of each cell.
    static func brightness(of pixels: PhotoTexturePixels, side: Int) -> [Float] {
        var result = [Float](repeating: 0, count: side * side)
        for cellY in 0..<side {
            let y0 = cellY * pixels.height / side
            let y1 = max(y0 + 1, (cellY + 1) * pixels.height / side)
            for cellX in 0..<side {
                let x0 = cellX * pixels.width / side
                let x1 = max(x0 + 1, (cellX + 1) * pixels.width / side)
                var sum: Float = 0
                var number: Float = 0
                for y in y0..<min(y1, pixels.height) {
                    for x in x0..<min(x1, pixels.width) {
                        let (red, green, blue) = pixels.rgb(x, y)
                        sum += 0.299 * red + 0.587 * green + 0.114 * blue
                        number += 1
                    }
                }
                result[cellY * side + cellX] = number > 0 ? sum / number : 0
            }
        }
        return result
    }

    private static func standardDeviation(of values: [Float]) -> Float {
        let mean = values.reduce(0, +) / Float(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(values.count)).squareRoot()
    }
}

// MARK: - Signature

/// A fingerprint of a tile, to find the same texture twice: maps reuse one image, so a scan over many of them finds it
/// again and again.
struct PhotoTextureSignature: Equatable, Sendable {
    /// Whether each cell of an 8 x 8 brightness grid is brighter than the grid's average.
    let bits: UInt64
    let red: Float
    let green: Float
    let blue: Float

    /// Tiles differing in at most this many of the 64 cells ...
    static let maximumDifferingBits = 8
    /// ... and by less than this in average color (0...1 per channel) are the same texture.
    static let maximumColorDistance: Float = 0.08

    init(bits: UInt64, red: Float, green: Float, blue: Float) {
        self.bits = bits
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ pixels: PhotoTexturePixels) {
        let grid = PhotoTextureQuality.brightness(of: pixels, side: 8)
        let mean = grid.reduce(0, +) / Float(grid.count)
        var bits: UInt64 = 0
        for (index, value) in grid.enumerated() where value > mean {
            bits |= 1 << UInt64(index)
        }
        var red: Float = 0, green: Float = 0, blue: Float = 0
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let pixel = pixels.rgb(x, y)
                red += pixel.red
                green += pixel.green
                blue += pixel.blue
            }
        }
        let count = Float(max(pixels.width * pixels.height, 1))
        self.init(bits: bits, red: red / count, green: green / count, blue: blue / count)
    }

    func isSameTexture(as other: PhotoTextureSignature) -> Bool {
        (bits ^ other.bits).nonzeroBitCount <= Self.maximumDifferingBits
            && max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue)) < Self.maximumColorDistance
    }
}
