// @copyright André Trettin

#if !os(visionOS)

import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Testing

/// Checks the reviewed reference images themselves, of every snapshot target.
@Suite(.tags(.snapshot))
struct SnapshotReferenceTests {
    /// `Snapshots/<variant>` of this checkout.
    private static let referenceRoot = URL(filePath: SnapshotReferenceLocation.directory(forTestFile: #filePath))
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// A reference of one colour, or of shades too close to tell apart, matches a view that draws nothing, so its
    /// test can never fail. Give white content `contrastSnapshotBackground()`; a view that cannot be drawn at all
    /// (a text input, a route without an item) needs no snapshot test.
    @Test(
        "No reference image is blank",
        .enabled(
            if: FileManager.default.fileExists(atPath: referenceRoot.path()),
            "The references are only all in one place in a repository checkout"
        )
    )
    func noReferenceIsBlank() throws {
        let files = try #require(
            FileManager.default.enumerator(at: Self.referenceRoot, includingPropertiesForKeys: nil)
        )
        var checkedCount = 0
        var blankReferences: [String] = []

        for case let file as URL in files where file.pathExtension == "png" {
            let deviation = try autoreleasepool { try Self.largestDeviation(in: file) }
            checkedCount += 1
            if deviation < Self.smallestVisibleDeviation {
                blankReferences.append(file.pathComponents.suffix(3).joined(separator: "/"))
            }
        }

        #expect(checkedCount > 0)
        #expect(blankReferences.sorted() == [])
    }

    /// A background gradient or a pale picture stays below this; text and symbols are far above it.
    private static let smallestVisibleDeviation = 8

    /// How far the channels of `file` get from their most frequent value, in steps of 255.
    private static func largestDeviation(in file: URL) throws -> Int {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil), "\(file.path())")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil), "\(file.path())")
        let context = try #require(CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data)
        var buffer = vImage_Buffer(
            data: pixels,
            height: vImagePixelCount(image.height),
            width: vImagePixelCount(image.width),
            rowBytes: context.bytesPerRow
        )
        return try histograms(of: &buffer).map { histogram in
            let dominant = histogram.indices.max { histogram[$0] < histogram[$1] } ?? 0
            return histogram.indices.filter { histogram[$0] > 0 }.map { abs($0 - dominant) }.max() ?? 0
        }.max() ?? 0
    }

    /// How often each value from 0 to 255 is in each of the four channels.
    private static func histograms(of buffer: inout vImage_Buffer) throws -> [[vImagePixelCount]] {
        // One block for the four channels, 256 counts each.
        var counts = [vImagePixelCount](repeating: 0, count: 4 * 256)
        let error = counts.withUnsafeMutableBufferPointer { block in
            var pointers = (0..<4).map { channel in block.baseAddress.map { $0 + channel * 256 } }
            return vImageHistogramCalculation_ARGB8888(&buffer, &pointers, vImage_Flags(kvImageNoFlags))
        }
        try #require(error == kvImageNoError)
        return (0..<4).map { Array(counts[$0 * 256..<($0 + 1) * 256]) }
    }
}

#endif
