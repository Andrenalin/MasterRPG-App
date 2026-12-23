// @copyright André Trettin

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum MapGeneratorImageRenderer {
    /// The PNG of the generated place, one pixel per canvas point so that the rooms and walls of the map lie on the picture.
    @MainActor
    static func pngData(of layout: RoomScanLayout, picture: MapGeneratorPicture) -> Data? {
        image(of: layout, picture: picture).flatMap(encode)
    }

    /// `pngData` with the encoding off the main actor, which only the drawing needs: a large place takes most of a second.
    @MainActor
    static func encodedPng(of layout: RoomScanLayout, picture: MapGeneratorPicture) async -> Data? {
        guard let image = image(of: layout, picture: picture) else { return nil }
        return await encodeOffCaller(image)
    }

    @MainActor
    private static func image(of layout: RoomScanLayout, picture: MapGeneratorPicture) -> CGImage? {
        let renderer = ImageRenderer(content: MapGeneratorFloorPlanView(layout: layout, picture: picture))
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.cgImage
    }

    @concurrent
    private static func encodeOffCaller(_ image: CGImage) async -> Data? {
        encode(image)
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
