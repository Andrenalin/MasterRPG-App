// @copyright André Trettin

import CoreGraphics
import Foundation

/// The weather a part of a land has, which decides what covers it and grows there.
enum MapLandscapeClimate: String, Codable, Sendable {
    case arctic
    case cold
    case temperate
    case steppe
    case desert
    case jungle
    /// A burnt waste.
    case ash
}

extension MapLandscapeBuilder {
    /// The climate at a point of a world: ice in the north through woods and steppe to desert and jungle in the south, its
    /// borders ragged, and one waste of ash in the west.
    ///
    /// - Parameter point: in the canvas points of the first map of the world.
    static func climate(at point: CGPoint, canvas: CGSize, seed: UInt64) -> MapLandscapeClimate {
        guard canvas.width > 0, canvas.height > 0 else { return .temperate }
        let noise = MapLandscapeNoise(seed: seed)
        let x = point.x / canvas.width
        let y = point.y / canvas.height
        // Bent in the large and frayed in the small, so that no border runs straight.
        let north = y + (noise.fractal(x * 5, y * 5, salt: 51, octaves: 4) - 0.5) * 0.3
            + (noise.fractal(x * 22, y * 22, salt: 53, octaves: 3) - 0.5) * 0.09
        var random = MapGeneratorRandom(seed: seed ^ 0x4153_4845)
        let waste = CGPoint(x: random.double(0.18...0.36), y: random.double(0.4...0.58))
        let ragged = (noise.fractal(x * 9, y * 9, salt: 52, octaves: 3) - 0.5) * 0.14
        if hypot(x - waste.x, (y - waste.y) * 1.3) + ragged < 0.13 { return .ash }
        return switch north {
        case ..<0.17: .arctic
        case ..<0.3: .cold
        case ..<0.62: .temperate
        case ..<0.72: .steppe
        case ..<0.86: .desert
        default: .jungle
        }
    }

    /// What covers a sample of a land with a climate.
    static func cover(_ climate: MapLandscapeClimate, height: Double, steep: Double, patch: Double) -> MapLandscapeGround {
        let ragged = height + (patch - 0.5) * 0.18
        // The mountains: bare rock, and snow on the highest where it is not too hot or too burnt for it.
        if ragged > 0.66 { return steep > 1.5 || climate == .desert || climate == .ash ? .rock : .snow }
        if ragged > 0.46 || steep > 1.2 { return climate == .arctic && steep <= 1.2 ? .snow : .rock }
        if height < 0.012, climate != .arctic, climate != .ash { return .sand }
        return switch climate {
        case .arctic: .snow
        case .cold: patch > 0.5 ? .forest : (patch < 0.38 ? .snow : .grass)
        case .temperate: height < 0.04 && patch < 0.4 ? .mud : (patch > 0.55 ? .forest : .grass)
        case .steppe: patch > 0.64 ? .grass : .steppe
        case .desert: .sand
        case .jungle: patch > 0.38 ? .jungle : .grass
        case .ash: .ash
        }
    }
}
