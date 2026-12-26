// @copyright André Trettin

#if !os(visionOS)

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

    /// A reference of one colour matches a view that draws nothing, so its test can never fail.
    /// Give white content `contrastSnapshotBackground()`; a view that cannot be drawn at all
    /// (a text input, a route without an item) needs no snapshot test.
    @Test(
        "No reference image is a single colour",
        .enabled(
            if: FileManager.default.fileExists(atPath: referenceRoot.path()),
            "The references are only all in one place in a repository checkout"
        )
    )
    func noReferenceIsSingleColour() throws {
        let files = try #require(
            FileManager.default.enumerator(at: Self.referenceRoot, includingPropertiesForKeys: nil)
        )
        var checkedCount = 0
        var blankReferences: [String] = []

        for case let file as URL in files where file.pathExtension == "png" {
            let isSingleColour = try autoreleasepool { try Self.isSingleColour(file) }
            checkedCount += 1
            if isSingleColour {
                blankReferences.append(file.pathComponents.suffix(3).joined(separator: "/"))
            }
        }

        #expect(checkedCount > 0)
        #expect(blankReferences.sorted() == [])
    }

    private static func isSingleColour(_ file: URL) throws -> Bool {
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
        // Every pixel equals its neighbour exactly when all of them are equal.
        return memcmp(pixels, pixels + 4, image.width * image.height * 4 - 4) == 0
    }
}

#endif
