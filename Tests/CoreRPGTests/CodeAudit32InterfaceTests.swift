// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import Testing

#if canImport(UIKit)
import UIKit
#endif

@testable import CoreRPG

/// CODE_AUDIT_32 §8: wrapped links, the navigator's children and the thumbnail crop.
@MainActor
@Suite("Code audit 32 interface: core")
struct CodeAudit32CoreInterfaceTests {
    @Test("A link wrapped into two equally long parts keeps both tap areas")
    func wrappedLink() throws {
        let link = LinkReplaceModel(name: "Red Wolf", module: .dice, linkNumber: 0, itemId: UUID(), entryId: nil, markDown: "Red Wolf", command: nil, range: "1".startIndex..<"1".endIndex)
        let locations = LinkHighLightLocations()

        locations.replace(with: [
            LinkLayoutMeasurement(link: link, runId: LinkLayoutMeasurement.runId(line: 0, run: 1), rect: CGRect(x: 60, y: 0, width: 30, height: 20)),
            LinkLayoutMeasurement(link: link, runId: LinkLayoutMeasurement.runId(line: 1, run: 0), rect: CGRect(x: 0, y: 20, width: 30, height: 20)),
        ])

        #expect(try #require(locations.locations.first).locations.count == 2)
    }

    @Test("Closing a sheet removes what it presented and keeps the stacks of the tabs")
    func presentedChildrenOnly() {
        let root = Navigator(configuration: NavigationConfiguration())
        let tab = Navigator(owner: .stack, name: "tab")
        let sheet = Navigator(owner: .presenter, name: "sheet")
        root.addChild(tab, dismissible: nil)
        root.addChild(sheet, dismissible: nil)
        // A test has no dismiss action to register the sheet with.
        sheet.wasPresented = true

        root.onDismissRemovePresentedChildren()

        #expect(root.children.map(\.name) == ["tab"])
    }

#if canImport(UIKit)
    @Test("A landscape picture's thumbnail shows its middle")
    func thumbnailIsCentred() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 144), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 256, height: 144))
            UIColor.green.setFill()
            context.fill(CGRect(x: 118, y: 0, width: 20, height: 144))
        }

        let thumbnail = try #require(await source.resize(to: CGSize(width: 64, height: 64), topAligned: true))
        let image = try #require(thumbnail.cgImage)
        let middle = try #require(image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(middle, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }

        #expect(pixel[1] > pixel[0])
    }
#endif
}
#endif
