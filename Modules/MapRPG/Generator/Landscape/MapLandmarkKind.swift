// @copyright André Trettin

import Foundation

/// A named sight of a landscape that is no settlement: it becomes a room of the map, like a village.
enum MapLandmarkKind: String, CaseIterable, Codable, Sendable {
    case ruins
    case watchtower
    case castle
    case temple
    case lair
    case stoneCircle
    case pyramid
    case jungleTemple

    var title: LocalizedStringResource {
        switch self {
        case .ruins: LocalizedStringResource("Ruins", bundle: .module)
        case .watchtower: LocalizedStringResource("Watchtower", bundle: .module)
        case .castle: LocalizedStringResource("Castle", bundle: .module)
        case .temple: LocalizedStringResource("Temple", bundle: .module)
        case .lair: LocalizedStringResource("Monster Lair", bundle: .module)
        case .stoneCircle: LocalizedStringResource("Stone Circle", bundle: .module)
        case .pyramid: LocalizedStringResource("Pyramid", bundle: .module)
        case .jungleTemple: LocalizedStringResource("Jungle Temple", bundle: .module)
        }
    }

    /// What the writing model is told it is, in English.
    var writerName: String {
        switch self {
        case .ruins: "ruin"
        case .watchtower: "watchtower"
        case .castle: "castle"
        case .temple: "temple"
        case .lair: "monster lair"
        case .stoneCircle: "stone circle"
        case .pyramid: "ancient pyramid"
        case .jungleTemple: "lost jungle temple"
        }
    }

    var sceneryKind: MapTerrainScenery.Kind {
        switch self {
        case .ruins: .ruins
        case .watchtower: .watchtower
        case .castle: .castle
        case .temple: .temple
        case .lair: .lair
        case .stoneCircle: .stoneCircle
        case .pyramid: .pyramid
        case .jungleTemple: .jungleTemple
        }
    }

    /// Half the width of its drawing, in hexes.
    var symbolRadius: Double {
        switch self {
        case .castle: 0.85
        case .pyramid, .jungleTemple: 0.78
        case .watchtower: 0.55
        case .ruins, .temple, .lair, .stoneCircle: 0.66
        }
    }
}
