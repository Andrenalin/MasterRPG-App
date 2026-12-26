// @copyright André Trettin

import Accelerate
import Foundation

/// One number per pixel, with the few image operations the picture analysis needs. A mask is a plane of zeros and ones.
struct MapPicturePlane: Sendable {
    /// A connected area of a mask.
    struct Area: Sendable {
        var pixels: [Int] = []
        var minX = Int.max
        var minY = Int.max
        var maxX = Int.min
        var maxY = Int.min

        var width: Int { maxX - minX + 1 }
        var height: Int { maxY - minY + 1 }
    }

    let width: Int
    let height: Int
    var values: [Float]

    init(width: Int, height: Int, values: [Float]) {
        self.width = width
        self.height = height
        self.values = values
    }

    init(width: Int, height: Int, repeating value: Float = 0) {
        self.init(width: width, height: height, values: [Float](repeating: value, count: width * height))
    }

    subscript(x: Int, y: Int) -> Float {
        values[y * width + x]
    }

    func map(_ transform: (Float) -> Float) -> MapPicturePlane {
        MapPicturePlane(width: width, height: height, values: values.map(transform))
    }

    func combined(with other: MapPicturePlane, _ transform: (Float, Float) -> Float) -> MapPicturePlane {
        var result = values
        for index in result.indices {
            result[index] = transform(result[index], other.values[index])
        }
        return MapPicturePlane(width: width, height: height, values: result)
    }

    /// The mean of the square of `2 * radius + 1` pixels around each pixel; the edge repeats beyond the picture.
    func blurred(_ radius: Int) -> MapPicturePlane {
        guard radius > 0 else { return self }
        let size = 2 * radius + 1
        let weights = [Float](repeating: 1 / Float(size), count: size)
        return filtered { source, target in
            vImageConvolve_PlanarF(&source, &target, nil, 0, 0, weights, 1, UInt32(size), 0, vImage_Flags(kvImageEdgeExtend))
        }.filtered { source, target in
            vImageConvolve_PlanarF(&source, &target, nil, 0, 0, weights, UInt32(size), 1, 0, vImage_Flags(kvImageEdgeExtend))
        }
    }

    /// The plane one filter of Accelerate makes of this one; `self` should the filter fail. Accelerate is compiled
    /// optimized, so the analysis stays usable in a debug build.
    private func filtered(_ filter: (inout vImage_Buffer, inout vImage_Buffer) -> vImage_Error) -> MapPicturePlane {
        var input = values
        var output = values
        let width = width
        let height = height
        let error = input.withUnsafeMutableBufferPointer { source in
            output.withUnsafeMutableBufferPointer { target in
                var sourceBuffer = vImage_Buffer(
                    data: source.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
                    rowBytes: width * MemoryLayout<Float>.stride
                )
                var targetBuffer = vImage_Buffer(
                    data: target.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
                    rowBytes: width * MemoryLayout<Float>.stride
                )
                return filter(&sourceBuffer, &targetBuffer)
            }
        }
        return error == kvImageNoError ? MapPicturePlane(width: width, height: height, values: output) : self
    }

    /// The mean of the pixels of `mask` around each pixel; `fallback` where there are next to none.
    func blurred(_ radius: Int, within mask: MapPicturePlane, fallback: Float = 0) -> MapPicturePlane {
        let sums = combined(with: mask, *).blurred(radius)
        let weights = mask.blurred(radius)
        return sums.combined(with: weights) { $1 > 0.02 ? $0 / $1 : fallback }
    }

    /// The mask grown by `radius` pixels in every direction.
    func grown(_ radius: Int) -> MapPicturePlane {
        guard radius > 0 else { return self }
        let least = 0.5 / Float((2 * radius + 1) * (2 * radius + 1))
        return blurred(radius).map { $0 > least ? 1 : 0 }
    }

    /// The mask shrunk by `radius` pixels from every side.
    func shrunk(_ radius: Int) -> MapPicturePlane {
        map { 1 - $0 }.grown(radius).map { 1 - $0 }
    }

    /// The highest (or lowest) value of the square around each pixel.
    private func extreme(_ radius: Int, isMaximum: Bool) -> MapPicturePlane {
        let size = vImagePixelCount(2 * radius + 1)
        return filtered { source, target in
            let flags = vImage_Flags(kvImageEdgeExtend)
            return isMaximum
                ? vImageMax_PlanarF(&source, &target, nil, 0, 0, size, size, flags)
                : vImageMin_PlanarF(&source, &target, nil, 0, 0, size, size, flags)
        }
    }

    /// Without the lines narrower than twice `radius`, dark or light: the grid of hexes drawn over a map.
    func withoutThinLines(_ radius: Int) -> MapPicturePlane {
        extreme(radius, isMaximum: true).extreme(radius, isMaximum: false)
            .extreme(radius, isMaximum: false).extreme(radius, isMaximum: true)
    }

    /// For each pixel of a mask, about how far the nearest pixel outside of it is; 0 outside.
    func depth() -> MapPicturePlane {
        var result = map { $0 > 0 ? Float(width + height) : 0 }
        let diagonal: Float = 1.414
        result.values.withUnsafeMutableBufferPointer { distances in
            for y in 0..<height {
                for x in 0..<width {
                    let index = y * width + x
                    var best = distances[index]
                    guard best > 0 else { continue }
                    if x > 0 { best = min(best, distances[index - 1] + 1) }
                    if y > 0 {
                        best = min(best, distances[index - width] + 1)
                        if x > 0 { best = min(best, distances[index - width - 1] + diagonal) }
                        if x < width - 1 { best = min(best, distances[index - width + 1] + diagonal) }
                    }
                    distances[index] = best
                }
            }
            for y in stride(from: height - 1, through: 0, by: -1) {
                for x in stride(from: width - 1, through: 0, by: -1) {
                    let index = y * width + x
                    var best = distances[index]
                    guard best > 0 else { continue }
                    if x < width - 1 { best = min(best, distances[index + 1] + 1) }
                    if y < height - 1 {
                        best = min(best, distances[index + width] + 1)
                        if x > 0 { best = min(best, distances[index + width - 1] + diagonal) }
                        if x < width - 1 { best = min(best, distances[index + width + 1] + diagonal) }
                    }
                    distances[index] = best
                }
            }
        }
        return result
    }

    /// The connected areas of a mask, in the order their first pixel comes.
    func areas() -> [Area] {
        var isTaken = [Bool](repeating: false, count: values.count)
        var result: [Area] = []
        var stack: [Int] = []
        for first in values.indices where values[first] > 0 && !isTaken[first] {
            var area = Area()
            isTaken[first] = true
            stack.append(first)
            while let index = stack.popLast() {
                let x = index % width
                let y = index / width
                area.pixels.append(index)
                area.minX = min(area.minX, x)
                area.minY = min(area.minY, y)
                area.maxX = max(area.maxX, x)
                area.maxY = max(area.maxY, y)
                func take(_ next: Int) {
                    guard values[next] > 0, !isTaken[next] else { return }
                    isTaken[next] = true
                    stack.append(next)
                }
                if x > 0 { take(index - 1) }
                if x < width - 1 { take(index + 1) }
                if y > 0 { take(index - width) }
                if y < height - 1 { take(index + width) }
            }
            result.append(area)
        }
        return result
    }
}
