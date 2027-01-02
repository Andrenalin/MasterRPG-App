// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import PDFKit

/// The lines of the tables on a scanned page. A digital page draws them and they are read from its drawing; on a scan
/// they are pixels of the picture, so they are traced there.
enum PdfScannedRules {
    /// The horizontal lines (without height) and vertical lines (without width) of `page`, in the coordinates of the
    /// readers (`PdfPageImage.bounds(of:)`).
    static func lines(of page: PDFPage) -> [CGRect] {
        let bounds = PdfPageImage.bounds(of: page)
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let scale = min(pixelsPerPoint, maximumSide / max(bounds.width, bounds.height))
        guard let picture = PdfPageImage.render(page, longSide: max(bounds.width, bounds.height) * scale),
              let context = CGContext(
                data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else { return [] }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard let data = context.data else { return [] }
        let pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: picture.width * picture.height))
        return lines(in: pixels, width: picture.width, height: picture.height, scale: scale).map { $0.offsetBy(dx: bounds.minX, dy: bounds.minY) }
    }

    /// The lines of a grey picture of `width` × `height` pixels, rows from the top, `scale` pixels to a point. The result
    /// is in points, the origin at the bottom left.
    static func lines(in pixels: [UInt8], width: Int, height: Int, scale: CGFloat) -> [CGRect] {
        guard pixels.count == width * height, scale > 0 else { return [] }
        let horizontal = traced(length: width, count: height, minimum: Int(minimumRowRule * scale)) { x, y in pixels[y * width + x] }
        let vertical = traced(length: height, count: width, minimum: Int(minimumColumnRule * scale)) { y, x in pixels[y * width + x] }
        // Ends that belong together are a few pixels apart on a page that lies askew: the grid finder wants them equal.
        let xEnds = snapped(horizontal.flatMap { [$0.start, $0.end] }, within: Int(endTolerance * scale))
        let yEnds = snapped(vertical.flatMap { [$0.start, $0.end] }, within: Int(endTolerance * scale))
        let rows = horizontal.map { line in
            let start = xEnds[line.start] ?? line.start, end = xEnds[line.end] ?? line.end
            return CGRect(x: CGFloat(start) / scale, y: (CGFloat(height) - line.position) / scale, width: CGFloat(end - start) / scale, height: 0)
        }
        let columns = vertical.map { line in
            let start = yEnds[line.start] ?? line.start, end = yEnds[line.end] ?? line.end
            return CGRect(x: line.position / scale, y: CGFloat(height - end) / scale, width: 0, height: CGFloat(end - start) / scale)
        }
        return rows + columns
    }

    /// A line along the first direction of a picture: from `start` to `end`, at `position` across.
    private struct Line {
        var start: Int
        var end: Int
        var position: CGFloat
    }

    /// The thin dark lines that run along `length`, among `count` rows across. `pixel(along, across)` reads the picture;
    /// swapping the two traces the other direction. A line may drift a pixel at a time (the page lies askew) and have
    /// small breaks, which a line of text does not bridge.
    private static func traced(length: Int, count: Int, minimum: Int, pixel: (Int, Int) -> UInt8) -> [Line] {
        guard length > 0, count > 2 * reach, minimum > 0 else { return [] }
        func isDark(_ along: Int, _ across: Int) -> Bool { pixel(along, across) < darkest }
        // Dark, and light a little to one side or the other: the inside of a picture or a filled bar is no line.
        func isThin(_ along: Int, _ across: Int) -> Bool {
            guard across >= reach, across < count - reach, isDark(along, across) else { return false }
            return !isDark(along, across - reach) && !isDark(along, across + reach)
        }
        var used = [Bool](repeating: false, count: length * count)
        var result: [Line] = []
        for across in reach..<(count - reach) {
            if Task.isCancelled { return [] }
            var along = 0
            while along < length {
                guard !used[across * length + along], isThin(along, across) else { along += 1; continue }
                var position = across, last = along, next = along + 1, dark = 1, sum = across
                var taken = [across * length + along]
                while next < length, next - last <= maximumBreak {
                    if let found = [position, position + 1, position - 1].first(where: { isThin(next, $0) }) {
                        position = found
                        last = next
                        dark += 1
                        sum += found
                        taken.append(found * length + next)
                    }
                    next += 1
                }
                let span = last - along + 1
                if span >= minimum, dark * 100 >= span * minimumShare {
                    let line = Line(start: along, end: last, position: CGFloat(sum) / CGFloat(dark))
                    // The pixels of a thick line are the same line.
                    for index in taken {
                        for offset in -reach...reach where used.indices.contains(index + offset * length) { used[index + offset * length] = true }
                    }
                    result.append(line)
                }
                along = last + 1
            }
        }
        return result
    }

    /// Maps each value to the mean of the values close to it.
    private static func snapped(_ values: [Int], within tolerance: Int) -> [Int: Int] {
        var groups: [[Int]] = []
        for value in values.sorted() {
            if let first = groups.last?.first, value - first <= tolerance {
                groups[groups.count - 1].append(value)
            } else {
                groups.append([value])
            }
        }
        var result: [Int: Int] = [:]
        for group in groups {
            let mean = group.reduce(0, +) / group.count
            for value in group { result[value] = mean }
        }
        return result
    }

    static let pixelsPerPoint: CGFloat = 2
    static let maximumSide: CGFloat = 2600
    /// A row rule is at least this long, in points; a column rule at least as high as two rows.
    static let minimumRowRule: CGFloat = 60
    static let minimumColumnRule: CGFloat = 24
    static let endTolerance: CGFloat = 5
    /// A grey below this is ink.
    private static let darkest: UInt8 = 175
    /// A line is at most about this many pixels thick.
    private static let reach = 4
    /// A break of this many pixels is bridged: where lines cross, and where the scan is faint.
    private static let maximumBreak = 5
    /// This share of a line's length is ink.
    private static let minimumShare = 85
}

#endif
