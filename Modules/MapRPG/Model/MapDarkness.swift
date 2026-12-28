// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI

/// The dark of the flashlight mode as one picture over the map, for the 2D map and the board of the 3D table: unseen ground is
/// covered, ground seen before is dim, and each light cuts its own soft hole. On a hex map only the cells left behind are
/// dimmed, as hidden cells have their fog.
public struct MapDarkness: Equatable, Sendable {
    public struct Light: Equatable, Sendable {
        let center: CGPoint
        let radius: CGFloat
        let outline: [CGPoint]
        /// A light of the map: only what lies inside `sight` of it is seen.
        var needsSight = false
        /// The light of a candle or torch, which colours what it falls on.
        var isFlame = false
    }

    let canvas: CGSize
    /// The colour of the map's cover.
    let red: Double
    let green: Double
    let blue: Double
    let lights: [Light]
    /// What the players' pins see, for the lights of the map.
    let sight: [[CGPoint]]
    let isHexMap: Bool
    /// The memory of a room map.
    let memory: MapFlashlight?
    /// The revealed hex cells the lights have left.
    let dimmed: [[CGPoint]]
    /// The ground seen in the dark, by night vision or darkvision: shown in grey where no light falls on it.
    let seenInDark: [[CGPoint]]

    /// How dark ground is that was seen before.
    static let rememberedDarkness = 0.72
    /// How dark ground is that is seen in the dark.
    static let darkSightDarkness = 0.3
    static let longSide: CGFloat = 1024
    /// The orange-yellow of a candle or torch, and how strongly it colours the ground next to it.
    static let flameColor = (red: 1.0, green: 0.6, blue: 0.08)
    static let flameOpacity = 0.32

    /// `nil` while the flashlight mode is off.
    /// - Parameters:
    ///   - entries: the rooms and walls shown, when they are not the map's own yet (the editor's working copy).
    ///   - pins: the pins shown, likewise.
    ///   - viewers: the party pins whose sight in the dark this shows; `nil` for all of them.
    @MainActor
    public init?(map: MapModel, entries: [MapEntryModel]? = nil, pins: [MapPinModel]? = nil, viewers: Set<UUID>? = nil) {
        guard map.isFlashlightOn, map.width > 0, map.height > 0 else { return nil }
        let entries = entries ?? map.entries
        canvas = CGSize(width: map.width, height: map.height)
        let color = map.displayConfig.color.resolve(in: EnvironmentValues())
        red = Double(color.red)
        green = Double(color.green)
        blue = Double(color.blue)
        let lighting = MapLighting(
            entries: entries, walls: map.walls, pins: pins ?? map.mapPins, canvas: canvas, pixelsPerMeter: map.pixelsPerMeter
        )
        isHexMap = lighting.isHexMap
        lights = lighting.sources.compactMap { source in
            let outline = lighting.outline(of: source)
            return outline.count >= 3
                ? Light(
                    center: source.position, radius: source.radius, outline: outline, needsSight: source.needsSight,
                    isFlame: source.isFlame
                )
                : nil
        }
        sight = lighting.sightOutlines()
        seenInDark = lighting.sightInDark(of: viewers)
        memory = lighting.isHexMap ? nil : map.flashlight
        let open = Set(lighting.openCells.map(\.id))
        dimmed = lighting.isHexMap ? entries.filter { $0.isHexGrid && $0.isShown && !open.contains($0.id) }.map(\.coordinates) : []
    }

    private func color(_ alpha: Double) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// The picture, its top row the top of the canvas, with the warm glow of candles and torches; `strength` scales how dark
    /// and how strong it is, for the game master's faint view.
    public func image(strength: Double = 1) -> CGImage? {
        guard let (context, space) = canvasContext() else { return nil }
        context.setAlpha(min(max(strength, 0), 1))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setAlpha(1)
        if isHexMap {
            context.setFillColor(color(Self.rememberedDarkness * 0.75))
            for cell in dimmed where cell.count >= 3 {
                context.addLines(between: cell)
                context.closePath()
                context.fillPath()
            }
        } else {
            context.setFillColor(color(1))
            context.fill(CGRect(origin: .zero, size: canvas))
            context.setBlendMode(.destinationOut)
            if let memory, memory.fits(canvas), let seen = Self.mask(of: memory) {
                // Drawn smoothly from the coarse grid, so the edge of what was seen is soft. A picture is drawn upside down
                // in a flipped context, so it is flipped back.
                context.saveGState()
                context.interpolationQuality = .high
                context.translateBy(x: 0, y: canvas.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(seen, in: CGRect(origin: .zero, size: canvas))
                context.restoreGState()
            }
            // What is seen in the dark is only a little dark, remembered or not: replaced, not taken off, so that the grid of
            // what was seen before does not show through. The lights come after and clear it.
            context.setBlendMode(.copy)
            context.setFillColor(color(Self.darkSightDarkness))
            fillSeenInDark(in: context)
            context.setBlendMode(.destinationOut)
            for light in lights { cut(light, out: context, space: space) }
            context.setBlendMode(.normal)
            glow(in: context)
        }
        context.endTransparencyLayer()
        return context.makeImage()
    }

    /// Where the picture below is shown in grey: what is seen in the dark, without what a light falls on, which keeps its color.
    /// The picture is to be laid over the map so that it takes the color away (`saturation`). `nil` when nobody sees in the
    /// dark. It has the size and the orientation of `image`.
    public func greyImage() -> CGImage? {
        guard !seenInDark.isEmpty, let (context, space) = canvasContext() else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        fillSeenInDark(in: context)
        context.setBlendMode(.destinationOut)
        for light in lights { cut(light, out: context, space: space) }
        return context.makeImage()
    }

    private func fillSeenInDark(in context: CGContext) {
        guard !seenInDark.isEmpty else { return }
        // All the outlines run the same way round, so filling them as one covers what any of them covers.
        for outline in seenInDark {
            context.addLines(between: outline)
            context.closePath()
        }
        context.fillPath()
    }

    /// An empty picture of the whole canvas to draw into, in canvas points with the origin at the top left, like the rooms.
    private func canvasContext(
        space: CGColorSpace? = CGColorSpace(name: CGColorSpace.sRGB), bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue
    ) -> (context: CGContext, space: CGColorSpace)? {
        let scale = Self.longSide / max(canvas.width, canvas.height)
        let width = max(1, Int((canvas.width * scale).rounded()))
        let height = max(1, Int((canvas.height * scale).rounded()))
        guard let space,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo
              ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        return (context, space)
    }

    /// Takes the dark away where one light falls: all of it near the source, then less along the exponential curve.
    private func cut(_ light: Light, out context: CGContext, space: CGColorSpace) {
        let colors = Self.steps.map { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: MapLighting.brightness(at: Double($0))) }
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: Self.steps) else { return }
        draw(gradient, of: light, in: context)
    }

    /// Colours what candles and torches light. Where several overlap the strongest counts, so that a party standing together
    /// does not turn the ground orange: their light is gathered in a grey picture first, which then masks the colour.
    private func glow(in context: CGContext) {
        let flames = lights.filter(\.isFlame)
        guard !flames.isEmpty else { return }
        let space = CGColorSpaceCreateDeviceGray()
        guard let (mask, _) = canvasContext(space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        let colors = Self.steps.compactMap {
            CGColor(colorSpace: space, components: [MapLighting.brightness(at: Double($0)), 1])
        }
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: Self.steps) else { return }
        mask.setBlendMode(.lighten)
        for light in flames { draw(gradient, of: light, in: mask) }
        guard let image = mask.makeImage() else { return }
        context.saveGState()
        // A picture is drawn upside down in a flipped context, so it is flipped back.
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(origin: .zero, size: canvas), mask: image)
        let color = Self.flameColor
        context.setFillColor(CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: Self.flameOpacity))
        context.fill(CGRect(origin: .zero, size: canvas))
        context.restoreGState()
    }

    private static let steps = (0...24).map { CGFloat($0) / 24 }

    /// Draws a gradient from the source of a light outwards, only where that light falls.
    private func draw(_ gradient: CGGradient, of light: Light, in context: CGContext) {
        // A light of the map that nobody can see stays dark.
        if light.needsSight, sight.isEmpty { return }
        context.saveGState()
        context.addLines(between: light.outline)
        context.closePath()
        context.clip()
        if light.needsSight {
            // All the outlines run the same way round, so the clip is what any one of them covers.
            for outline in sight {
                context.addLines(between: outline)
                context.closePath()
            }
            context.clip()
        }
        context.drawRadialGradient(
            gradient, startCenter: light.center, startRadius: 0, endCenter: light.center, endRadius: light.radius, options: []
        )
        context.restoreGState()
    }

    /// The memory as a picture: opaque enough where seen to leave the dim dark, clear elsewhere.
    private static func mask(of memory: MapFlashlight) -> CGImage? {
        let alpha = UInt8(((1 - rememberedDarkness) * 255).rounded())
        var pixels = [UInt8](repeating: 0, count: memory.columns * memory.rows * 4)
        for row in 0..<memory.rows {
            for column in 0..<memory.columns where memory.isExplored(column: column, row: row) {
                pixels[(row * memory.columns + column) * 4 + 3] = alpha
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: memory.columns, height: memory.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: memory.columns * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
