// @copyright André Trettin

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Draws the scan from above as the picture of the map: the floors, the walls, the doors and the windows.
struct RoomScanFloorPlanView: View {
    let layout: RoomScanLayout
    /// Whether the doors are in the picture. The map draws its doors itself, so that they can be opened; the picture of a map
    /// has none.
    var drawsDoors = true

    var body: some View {
        Canvas { context, _ in
            for room in layout.rooms where room.outline.count >= 3 {
                var path = Path()
                path.addLines(room.outline)
                path.closeSubpath()
                context.fill(path, with: .color(Color(white: 0.93)))
            }
            let thickness = max(layout.pixelsPerMeter * 0.12, 3)
            for piece in layout.pieces {
                var path = Path()
                path.move(to: piece.start)
                path.addLine(to: piece.end)
                switch piece.kind {
                case .wall, .opening:
                    context.stroke(path, with: .color(Color(white: 0.12)), style: StrokeStyle(lineWidth: thickness, lineCap: .square))
                case .door:
                    guard drawsDoors else { continue }
                    context.stroke(path, with: .color(Color(red: 0.55, green: 0.33, blue: 0.14)), style: StrokeStyle(lineWidth: thickness * 0.8, lineCap: .butt))
                case .window:
                    context.stroke(path, with: .color(Color(red: 0.35, green: 0.62, blue: 0.85)), style: StrokeStyle(lineWidth: thickness * 0.8, lineCap: .butt))
                }
            }
        }
        .frame(width: layout.canvasSize.width, height: layout.canvasSize.height)
        .background(Color.white)
    }
}

enum RoomScanImageRenderer {
    /// The PNG of the floor plan, one pixel per canvas point so that the rooms and walls of the map lie on the picture.
    @MainActor
    static func pngData(of layout: RoomScanLayout, drawsDoors: Bool = false) -> Data? {
        image(of: layout, drawsDoors: drawsDoors).flatMap(png(of:))
    }

    /// `pngData(of:drawsDoors:)` with the PNG written off the main actor: a building can be thousands of pixels wide.
    @MainActor
    static func encodedPng(of layout: RoomScanLayout) async -> Data? {
        guard let image = image(of: layout, drawsDoors: false) else { return nil }
        return await encoded(image)
    }

    @concurrent
    private static func encoded(_ image: CGImage) async -> Data? {
        png(of: image)
    }

    @MainActor
    private static func image(of layout: RoomScanLayout, drawsDoors: Bool) -> CGImage? {
        let renderer = ImageRenderer(content: RoomScanFloorPlanView(layout: layout, drawsDoors: drawsDoors))
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.cgImage
    }

    nonisolated private static func png(of image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
