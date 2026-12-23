// @copyright André Trettin

import CoreGraphics
import Foundation

/// Seeded value noise: the same seed gives the same ground on every device and every run.
struct MapLandscapeNoise: Sendable {
    let seed: UInt64

    private func lattice(_ x: Int, _ y: Int, _ salt: UInt64) -> Double {
        var value = seed &+ salt &* 0x9E37_79B9_7F4A_7C15
        value ^= UInt64(bitPattern: Int64(x)) &* 0x8DA6_B343_C2B2_AE35
        value ^= UInt64(bitPattern: Int64(y)) &* 0xD816_3841_9E37_79B1
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((value ^ (value >> 31)) >> 11) / Double(1 << 53)
    }

    /// Smooth noise between 0 and 1 that changes about once per unit.
    func value(_ x: Double, _ y: Double, salt: UInt64) -> Double {
        let left = x.rounded(.down)
        let top = y.rounded(.down)
        let column = Int(left)
        let row = Int(top)
        func ease(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }
        let tx = ease(x - left)
        let ty = ease(y - top)
        let upper = lattice(column, row, salt) * (1 - tx) + lattice(column + 1, row, salt) * tx
        let lower = lattice(column, row + 1, salt) * (1 - tx) + lattice(column + 1, row + 1, salt) * tx
        return upper * (1 - ty) + lower * ty
    }

    /// Noise with ever finer detail on top, between 0 and 1.
    func fractal(_ x: Double, _ y: Double, salt: UInt64, octaves: Int = 5) -> Double {
        var sum = 0.0
        var weight = 0.5
        var total = 0.0
        var frequency = 1.0
        for octave in 0..<octaves {
            sum += value(x * frequency, y * frequency, salt: salt &+ UInt64(octave) &* 101) * weight
            total += weight
            weight *= 0.5
            frequency *= 2.03
        }
        return sum / total
    }

    /// Sharp crests, for mountain chains, between 0 and 1.
    func ridged(_ x: Double, _ y: Double, salt: UInt64, octaves: Int = 4) -> Double {
        var sum = 0.0
        var weight = 0.5
        var total = 0.0
        var frequency = 1.0
        for octave in 0..<octaves {
            let crest = 1 - abs(value(x * frequency, y * frequency, salt: salt &+ UInt64(octave) &* 131) * 2 - 1)
            sum += crest * crest * weight
            total += weight
            weight *= 0.5
            frequency *= 2.1
        }
        return sum / total
    }
}

/// The raster the ground is computed on: samples spread evenly over the canvas, the outer ones on its edges.
struct MapLandscapeRaster: Equatable, Sendable {
    let columns: Int
    let rows: Int
    let canvas: CGSize

    /// - Parameter longSide: the samples along the longer side.
    init(canvas: CGSize, longSide: Int = 257) {
        self.canvas = canvas
        let wide = canvas.width >= canvas.height
        let ratio = wide ? canvas.height / max(canvas.width, 1) : canvas.width / max(canvas.height, 1)
        let shortSide = max(2, Int((Double(longSide - 1) * ratio).rounded()) + 1)
        columns = wide ? longSide : shortSide
        rows = wide ? shortSide : longSide
    }

    var count: Int { columns * rows }

    var spacing: Double { canvas.width / Double(columns - 1) }

    func point(_ index: Int) -> CGPoint {
        CGPoint(
            x: Double(index % columns) * canvas.width / Double(columns - 1),
            y: Double(index / columns) * canvas.height / Double(rows - 1)
        )
    }

    /// The sample nearest to a point of the canvas.
    func index(at point: CGPoint) -> Int {
        let column = min(max(Int((point.x / canvas.width * Double(columns - 1)).rounded()), 0), columns - 1)
        let row = min(max(Int((point.y / canvas.height * Double(rows - 1)).rounded()), 0), rows - 1)
        return row * columns + column
    }

    func isEdge(_ index: Int) -> Bool {
        let column = index % columns
        let row = index / columns
        return column == 0 || row == 0 || column == columns - 1 || row == rows - 1
    }

    /// Calls `body` with each of the up to eight samples around `index` and how far it is, in samples.
    func forNeighbors(of index: Int, _ body: (Int, Double) -> Void) {
        let column = index % columns
        let row = index / columns
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let x = column + dx
                let y = row + dy
                guard x >= 0, y >= 0, x < columns, y < rows else { continue }
                body(y * columns + x, dx != 0 && dy != 0 ? 2.0.squareRoot() : 1)
            }
        }
    }

    /// The value at a point of the canvas, read between the four samples around it.
    func value(of values: [Float], at point: CGPoint) -> Float {
        let column = min(max(point.x / canvas.width, 0), 1) * Double(columns - 1)
        let row = min(max(point.y / canvas.height, 0), 1) * Double(rows - 1)
        let left = min(Int(column), columns - 2)
        let top = min(Int(row), rows - 2)
        let tx = Float(column - Double(left))
        let ty = Float(row - Double(top))
        let upper = values[top * columns + left] * (1 - tx) + values[top * columns + left + 1] * tx
        let lower = values[(top + 1) * columns + left] * (1 - tx) + values[(top + 1) * columns + left + 1] * tx
        return upper * (1 - ty) + lower * ty
    }
}

/// A queue that gives the lowest value first; equal values come in the order of their index, so results repeat.
struct MapLandscapeQueue {
    private var items: [(value: Double, index: Int)] = []

    var isEmpty: Bool { items.isEmpty }

    private func isLower(_ a: Int, _ b: Int) -> Bool {
        (items[a].value, items[a].index) < (items[b].value, items[b].index)
    }

    mutating func insert(_ index: Int, value: Double) {
        items.append((value, index))
        var child = items.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard isLower(child, parent) else { return }
            items.swapAt(child, parent)
            child = parent
        }
    }

    mutating func popLowest() -> (value: Double, index: Int)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let lowest = items.removeLast()
        var parent = 0
        while true {
            var next = parent
            let left = 2 * parent + 1
            if left < items.count, isLower(left, next) { next = left }
            if left + 1 < items.count, isLower(left + 1, next) { next = left + 1 }
            guard next != parent else { return lowest }
            items.swapAt(parent, next)
            parent = next
        }
    }
}
