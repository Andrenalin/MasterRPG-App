// @copyright André Trettin

#if !os(tvOS)

import Accelerate
import CoreGraphics
import Foundation

/// Where a picture lies on a map.
struct MapPictureMatch: Equatable, Sendable {
    /// In fractions of the width and height of the map.
    var rect: CGRect
    /// How alike the picture and that part of the map are, from -1 to 1.
    var score: Double

    /// Below this a picture does not show a part of the map. Parts of a map score 0.78 and more in the tests, other
    /// pictures (logos, drawings) below 0.72.
    static let threshold = 0.74

    var isFound: Bool { score >= Self.threshold }
}

/// Finds where a picture lies on an overview map, at whatever scale: a page of a map book is a part of the same drawing,
/// often with names and hexes the overview does not have.
///
/// The picture is shrunk to every size it could have on the map and correlated with it (normalized cross correlation,
/// through FFTs), first on a small copy of the map, then around the best finds on a larger one.
struct MapPictureLocator: Sendable {
    /// The widths of the two copies of the map that are searched.
    private static let coarseWidth = 360.0
    private static let fineWidth = 840.0
    /// How far a picture may reach over the edge of the map, as a share of the map: an overview often cuts its sea short.
    private static let margin = 0.08
    /// The smallest share of the map's width a picture can show.
    private static let smallestShare = 0.035
    /// The smallest width in pixels a shrunk picture still says something at.
    private static let smallestWidth = 14
    /// Larger pictures are less likely to fit somewhere by chance, so they win near ties.
    private static let sizeBonus = 0.08
    /// Below this mean color saturation (0...255) a picture is a gray drawing.
    private static let graySaturation = 12.0

    private let coarse: Level
    private let fine: Level
    private let isMapInColor: Bool

    init?(map: CGImage) {
        guard let coarse = Level(map, width: Self.coarseWidth), let fine = Level(map, width: Self.fineWidth) else { return nil }
        self.coarse = coarse
        self.fine = fine
        isMapInColor = Self.saturation(of: map) >= Self.graySaturation
    }

    /// `init` off the caller's actor: it draws the map, builds two padded copies and runs two FFTs.
    @concurrent
    static func prepared(for map: CGImage) async -> MapPictureLocator? {
        MapPictureLocator(map: map)
    }

    /// Whether a picture can show a part of the map at all: a gray drawing is none of a colored map.
    func canShowMap(_ picture: CGImage) -> Bool {
        !isMapInColor || Self.saturation(of: picture) >= Self.graySaturation
    }

    /// The best place of `picture` on the map; `nil` for a gray drawing and when cancelled. The caller decides with
    /// `MapPictureMatch.isFound` whether it really is there.
    @concurrent
    nonisolated func locate(_ picture: CGImage) async -> MapPictureMatch? {
        guard canShowMap(picture) else { return nil }
        // Each with the upper left corner of the place, in fractions of the map.
        var candidates: [(rank: Double, share: Double, origin: CGPoint)] = []
        var share = Self.smallestShare
        // The margin allows a picture that is wider than the map.
        while share <= 1 + Self.margin {
            guard !Task.isCancelled else { return nil }
            let width = Int((share * coarse.width).rounded())
            if width >= Self.smallestWidth, let template = Template(picture, width: width, maximumHeight: coarse.paddedHeight),
               let best = coarse.best(of: template) {
                let origin = coarse.rect(x: best.x, y: best.y, of: template).origin
                candidates.append((best.score + Self.sizeBonus * log(share), share, origin))
            }
            share *= 1.04
        }

        var result: (rank: Double, match: MapPictureMatch)?
        for candidate in candidates.sorted(by: { $0.rank > $1.rank }).prefix(4) {
            let x = Int((candidate.origin.x * fine.width).rounded())
            let y = Int((candidate.origin.y * fine.height).rounded())
            for step in -2...2 {
                guard !Task.isCancelled else { return nil }
                let share = candidate.share * pow(1.014, Double(step))
                guard let template = Template(picture, width: Int((share * fine.width).rounded()), maximumHeight: fine.paddedHeight),
                      let best = fine.best(of: template, near: (x, y), within: 10) else { continue }
                let rank = best.score + Self.sizeBonus * log(share)
                if rank > result?.rank ?? -.infinity {
                    result = (rank, MapPictureMatch(rect: fine.rect(x: best.x, y: best.y, of: template), score: best.score))
                }
            }
        }
        return result?.match
    }

    // MARK: - Pictures as numbers

    /// The pixels of a picture as red, green, blue and unused, shrunk to `width` by `height`.
    private static func pixels(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? pixels : nil
    }

    /// One number per pixel. Water is blue and land is not, which tells more about a map than how light it is.
    private static func values(of pixels: [UInt8]) -> [Float] {
        let count = pixels.count / 4
        return [Float](unsafeUninitializedCapacity: count) { values, initialized in
            var index = 0
            while index < count {
                values[index] = Float(pixels[4 * index]) * 0.5 + Float(pixels[4 * index + 1]) * 0.5
                    - Float(pixels[4 * index + 2]) * 0.6
                index += 1
            }
            initialized = count
        }
    }

    /// The mean difference between the strongest and the weakest color of a pixel. Paper white is left out.
    private static func saturation(of image: CGImage) -> Double {
        let side = 64
        guard let pixels = pixels(of: image, width: side, height: side) else { return 0 }
        var sum = 0
        var count = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let low = min(pixels[index], pixels[index + 1], pixels[index + 2])
            guard low < 235 else { continue }
            sum += Int(max(pixels[index], pixels[index + 1], pixels[index + 2])) - Int(low)
            count += 1
        }
        return count == 0 ? 0 : Double(sum) / Double(count)
    }

    /// A shrunk picture, with its mean taken away.
    private struct Template {
        var width: Int
        var height: Int
        var values: [Float]
        /// The square root of the sum of the squares of `values`.
        var norm: Float

        /// - Parameter maximumHeight: a taller template fits nowhere. A strip of a picture would take a lot of memory to shrink
        ///   only to be turned down.
        init?(_ image: CGImage, width: Int, maximumHeight: Int) {
            guard width > 1, image.width > 0 else { return nil }
            let height = max(2, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
            guard height <= maximumHeight, let pixels = MapPictureLocator.pixels(of: image, width: width, height: height) else { return nil }
            var values = MapPictureLocator.values(of: pixels)
            values = vDSP.add(-vDSP.mean(values), values)
            let norm = vDSP.sumOfSquares(values).squareRoot()
            // One flat color fits everywhere and nowhere.
            guard norm / Float(values.count).squareRoot() > 2 else { return nil }
            self.width = width
            self.height = height
            self.values = values
            self.norm = norm
        }
    }

    // MARK: - Correlation

    /// The map at one size, with its margin, ready to be searched.
    private struct Level: Sendable {
        /// The width of the map itself, without the margin.
        let width: Double
        let height: Double
        private let marginX: Int
        private let marginY: Int
        private let columns: Int
        private let rows: Int
        /// The sides of the FFT, powers of two.
        private let log2Columns: Int
        private let log2Rows: Int
        private let setup: FFT
        /// The height of the map with its margin.
        var paddedHeight: Int { rows }
        private let real: [Float]
        private let imaginary: [Float]
        /// Sums of all values above and left of a pixel, and of their squares.
        private let sums: [Double]
        private let squares: [Double]

        init?(_ map: CGImage, width: Double) {
            guard map.width > 0, map.height > 0 else { return nil }
            let inner = Int(width)
            let innerHeight = max(2, Int((Double(map.height) * width / Double(map.width)).rounded()))
            guard let pixels = MapPictureLocator.pixels(of: map, width: inner, height: innerHeight) else { return nil }
            let values = MapPictureLocator.values(of: pixels)
            let marginX = Int(width * MapPictureLocator.margin)
            let marginY = Int(Double(innerHeight) * MapPictureLocator.margin)
            let columns = inner + 2 * marginX
            let rows = innerHeight + 2 * marginY
            var padded = [Float](repeating: 0, count: columns * rows)
            for row in 0..<rows {
                let source = min(max(row - marginY, 0), innerHeight - 1) * inner
                for column in 0..<columns {
                    padded[row * columns + column] = values[source + min(max(column - marginX, 0), inner - 1)]
                }
            }
            var sums = [Double](repeating: 0, count: (columns + 1) * (rows + 1))
            var squares = sums
            for row in 0..<rows {
                var sum = 0.0
                var square = 0.0
                for column in 0..<columns {
                    let value = Double(padded[row * columns + column])
                    sum += value
                    square += value * value
                    let index = (row + 1) * (columns + 1) + column + 1
                    sums[index] = sums[index - columns - 1] + sum
                    squares[index] = squares[index - columns - 1] + square
                }
            }
            self.width = width
            height = Double(innerHeight)
            self.marginX = marginX
            self.marginY = marginY
            self.columns = columns
            self.rows = rows
            self.sums = sums
            self.squares = squares
            log2Columns = Int(log2(Double(columns)).rounded(.up))
            log2Rows = Int(log2(Double(rows)).rounded(.up))
            var real = Self.spread(padded, columns: columns, to: 1 << log2Columns, rows: 1 << log2Rows)
            var imaginary = [Float](repeating: 0, count: real.count)
            guard let setup = FFT(log2Size: max(log2Columns, log2Rows)) else { return nil }
            self.setup = setup
            Self.transform(&real, &imaginary, setup: setup, log2Columns: log2Columns, log2Rows: log2Rows, direction: FFTDirection(kFFTDirection_Forward))
            self.real = real
            self.imaginary = imaginary
        }

        /// Where a template found at `x`, `y` of the padded map lies, in fractions of the map.
        func rect(x: Int, y: Int, of template: Template) -> CGRect {
            CGRect(
                x: Double(x - marginX) / width, y: Double(y - marginY) / height,
                width: Double(template.width) / width, height: Double(template.height) / height
            )
        }

        /// The place where `template` fits best; `near` and `within` limit the search to around a place of the map itself.
        func best(of template: Template, near: (x: Int, y: Int)? = nil, within: Int = 0) -> (score: Double, x: Int, y: Int)? {
            let lastX = columns - template.width
            let lastY = rows - template.height
            guard lastX >= 0, lastY >= 0 else { return nil }
            var xs = 0...lastX
            var ys = 0...lastY
            if let near {
                let x = min(max(near.x + marginX, 0), lastX)
                let y = min(max(near.y + marginY, 0), lastY)
                xs = max(0, x - within)...min(lastX, x + within)
                ys = max(0, y - within)...min(lastY, y + within)
            }

            let fftColumns = 1 << log2Columns
            let fftRows = 1 << log2Rows
            var templateReal = Self.spread(template.values, columns: template.width, to: fftColumns, rows: fftRows)
            var templateImaginary = [Float](repeating: 0, count: templateReal.count)
            Self.transform(&templateReal, &templateImaginary, setup: setup, log2Columns: log2Columns, log2Rows: log2Rows, direction: FFTDirection(kFFTDirection_Forward))
            // The map times the conjugate of the template is their correlation.
            var productReal = vDSP.add(vDSP.multiply(real, templateReal), vDSP.multiply(imaginary, templateImaginary))
            var productImaginary = vDSP.subtract(vDSP.multiply(imaginary, templateReal), vDSP.multiply(real, templateImaginary))
            Self.transform(&productReal, &productImaginary, setup: setup, log2Columns: log2Columns, log2Rows: log2Rows, direction: FFTDirection(kFFTDirection_Inverse))

            let count = xs.count
            let area = Double(template.width * template.height)
            let stride = columns + 1
            var top: (score: Double, x: Int, y: Int)?
            var sum = [Double](repeating: 0, count: count)
            var square = sum
            var correlation = sum
            // The inverse transform is not scaled.
            let scale = 1 / Double(fftColumns * fftRows) / Double(template.norm)
            for y in ys {
                Self.boxes(of: sums, stride: stride, x: xs.lowerBound, y: y, width: template.width, height: template.height, into: &sum)
                Self.boxes(of: squares, stride: stride, x: xs.lowerBound, y: y, width: template.width, height: template.height, into: &square)
                // The deviation of the map under the template: the square root of the squares less the mean's share.
                var deviation = vDSP.subtract(square, vDSP.divide(vDSP.multiply(sum, sum), area))
                deviation = vDSP.threshold(deviation, to: area, with: .clampToThreshold)
                deviation = vForce.sqrt(deviation)
                productReal.withUnsafeBufferPointer { product in
                    correlation.withUnsafeMutableBufferPointer { result in
                        vDSP_vspdp(product.baseAddress! + y * fftColumns + xs.lowerBound, 1, result.baseAddress!, 1, vDSP_Length(count))
                    }
                }
                let scores = vDSP.divide(vDSP.multiply(scale, correlation), deviation)
                let (index, score) = vDSP.indexOfMaximum(scores)
                if score > top?.score ?? -.infinity {
                    top = (score, xs.lowerBound + Int(index), y)
                }
            }
            return top
        }

        /// The sums of the boxes of one row of places, from the running sums.
        private static func boxes(of table: [Double], stride: Int, x: Int, y: Int, width: Int, height: Int, into result: inout [Double]) {
            let count = vDSP_Length(result.count)
            table.withUnsafeBufferPointer { table in
                result.withUnsafeMutableBufferPointer { result in
                    let top = table.baseAddress! + y * stride + x
                    let bottom = table.baseAddress! + (y + height) * stride + x
                    let out = result.baseAddress!
                    // bottom right - top right - bottom left + top left
                    vDSP_vsubD(top + width, 1, bottom + width, 1, out, 1, count)
                    vDSP_vsubD(bottom, 1, out, 1, out, 1, count)
                    vDSP_vaddD(out, 1, top, 1, out, 1, count)
                }
            }
        }

        /// `values` in the upper left corner of an otherwise empty field.
        private static func spread(_ values: [Float], columns: Int, to width: Int, rows: Int) -> [Float] {
            var field = [Float](repeating: 0, count: width * rows)
            field.withUnsafeMutableBufferPointer { field in
                values.withUnsafeBufferPointer { values in
                    for row in 0..<values.count / columns {
                        (field.baseAddress! + row * width).update(from: values.baseAddress! + row * columns, count: columns)
                    }
                }
            }
            return field
        }

        private static func transform(
            _ real: inout [Float], _ imaginary: inout [Float], setup: FFT, log2Columns: Int, log2Rows: Int, direction: FFTDirection
        ) {
            real.withUnsafeMutableBufferPointer { real in
                imaginary.withUnsafeMutableBufferPointer { imaginary in
                    var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                    vDSP_fft2d_zip(setup.setup, &split, 1, 0, vDSP_Length(log2Columns), vDSP_Length(log2Rows), direction)
                }
            }
        }
    }

    /// The tables of the FFT of one level, made once. They are only read after that, so searches may share them.
    private final class FFT: @unchecked Sendable {
        let setup: FFTSetup

        init?(log2Size: Int) {
            guard let setup = vDSP_create_fftsetup(vDSP_Length(log2Size), FFTRadix(kFFTRadix2)) else { return nil }
            self.setup = setup
        }

        deinit {
            vDSP_destroy_fftsetup(setup)
        }
    }
}

#endif
