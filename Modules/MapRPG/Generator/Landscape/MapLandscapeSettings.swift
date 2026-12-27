// @copyright André Trettin

import CoreGraphics
import Foundation

/// What one hex of a landscape stands for. It decides what grows and stands on the ground, and how large it is drawn.
/// The cases stand from the widest to the closest: the order of the wizard's picker.
enum MapLandscapeScale: String, CaseIterable, Identifiable, Codable, Sendable {
    /// A whole world: a hex is about 50 km. Mountain ranges, great rivers, cities.
    case world
    /// Overland travel: a hex is about 5 km. Forests, rivers, settlements.
    case region
    /// The country around a place: a hex is about 500 m. Woods, streams, tracks.
    case local
    /// An encounter: a hex is a step of 1.5 m. Single trees, boulders, streams.
    case battlefield

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .world: LocalizedStringResource("World", bundle: .module)
        case .region: LocalizedStringResource("Region", bundle: .module)
        case .local: LocalizedStringResource("Local Area", bundle: .module)
        case .battlefield: LocalizedStringResource("Battlefield", bundle: .module)
        }
    }

    /// What a hex of this scale opens into; `nil` where there is nothing closer.
    var child: MapLandscapeScale? {
        switch self {
        case .world: .region
        case .region: .local
        case .local: .battlefield
        case .battlefield: nil
        }
    }

    /// Whether the settlements of this scale are places of their own: they have names, rooms on the map, and can be opened.
    var hasSettlements: Bool {
        self != .battlefield
    }

    /// The meters a hex of a battlefield is wide.
    static let battlefieldHexMeters = 1.5
}

enum MapLandscapeKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case hills
    case mountains
    case coast
    case desert
    case swamp
    case arctic
    case volcanic
    /// A whole world: continents and islands with every climate from ice to jungle.
    case continents

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .hills: LocalizedStringResource("Temperate Hills", bundle: .module)
        case .mountains: LocalizedStringResource("Alpine Mountains", bundle: .module)
        case .coast: LocalizedStringResource("Coast and Islands", bundle: .module)
        case .desert: LocalizedStringResource("Desert and Canyons", bundle: .module)
        case .swamp: LocalizedStringResource("Swamp", bundle: .module)
        case .arctic: LocalizedStringResource("Arctic", bundle: .module)
        case .volcanic: LocalizedStringResource("Volcanic Island", bundle: .module)
        case .continents: LocalizedStringResource("All Landscapes", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .hills: "tree"
        case .mountains: "mountain.2"
        case .coast: "water.waves"
        case .desert: "sun.max"
        case .swamp: "drop"
        case .arctic: "snowflake"
        case .volcanic: "flame"
        case .continents: "globe.europe.africa"
        }
    }

    /// The share of the ground that lies under water.
    var waterShare: Double {
        switch self {
        case .hills: 0.06
        case .mountains: 0.04
        case .coast: 0.45
        case .desert: 0
        case .swamp: 0.3
        case .arctic: 0.2
        case .volcanic: 0.38
        case .continents: 0.55
        }
    }

    /// How high this kind of land rises, compared with the others.
    var reliefFactor: Double {
        switch self {
        case .hills: 0.8
        case .mountains: 1.3
        case .coast: 0.8
        case .desert: 0.8
        case .swamp: 0.3
        case .arctic: 1
        case .volcanic: 1.25
        case .continents: 1
        }
    }
}

/// How the map picture is drawn.
enum MapLandscapeLook: String, CaseIterable, Identifiable, Codable, Sendable {
    case painted
    case parchment
    case topographic

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .painted: LocalizedStringResource("Painted", bundle: .module)
        case .parchment: LocalizedStringResource("Parchment Map", bundle: .module)
        case .topographic: LocalizedStringResource("Topographic", bundle: .module)
        }
    }
}

enum MapLandscapeSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case medium
    case large
    case huge

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .small: LocalizedStringResource("Small", bundle: .module)
        case .medium: LocalizedStringResource("Medium", bundle: .module)
        case .large: LocalizedStringResource("Large", bundle: .module)
        case .huge: LocalizedStringResource("Huge", bundle: .module)
        }
    }

    /// Hexes across and down.
    var hexes: (columns: Int, rows: Int) {
        switch self {
        case .small: (16, 12)
        case .medium: (22, 16)
        case .large: (30, 22)
        case .huge: (40, 30)
        }
    }
}

enum MapLandscapeRelief: String, CaseIterable, Identifiable, Codable, Sendable {
    case gentle
    case normal
    case dramatic

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .gentle: LocalizedStringResource("Gentle", bundle: .module)
        case .normal: LocalizedStringResource("Normal", bundle: .module)
        case .dramatic: LocalizedStringResource("Dramatic", bundle: .module)
        }
    }

    /// The highest ground as a share of the longer side of the map, before the kind of land's factor.
    var share: Double {
        switch self {
        case .gentle: 0.065
        case .normal: 0.11
        case .dramatic: 0.16
        }
    }
}

struct MapLandscapeSettings: Equatable, Codable, Sendable {
    var scale = MapLandscapeScale.region
    var kind = MapLandscapeKind.hills
    var look = MapLandscapeLook.painted
    var size = MapLandscapeSize.medium
    var relief = MapLandscapeRelief.normal
    var hasRivers = true
    /// Settlements with their roads on a region, a path across a battlefield.
    var hasRoads = true
    var seed: UInt64 = 1
    var name = ""
    /// Optional, so that records stored without it are still read; see `showsGrid`.
    var hidesGrid: Bool?
    /// How many settlements a region gets where a story needs a village for each of its places; `nil` is as many as the size
    /// holds. Optional, like `hidesGrid`.
    var wantedSettlements: Int?
    /// The climate of a closer look at a part of a world, which the kind of land alone does not say; `nil` for none.
    var climate: MapLandscapeClimate?

    /// Whether the hex lines are painted into the picture. The map has its hex cells either way.
    var showsGrid: Bool {
        get { hidesGrid != true }
        set { hidesGrid = newValue ? nil : true }
    }

    /// The corner radius of a hex in canvas points, which is also the map's hex scale.
    static let hexRadius = 48.0
    static let hexWidth = 3.0.squareRoot() * hexRadius

    /// The canvas the picture, the hex grid and the terrain cover.
    var canvasSize: CGSize {
        let hexes = size.hexes
        return CGSize(
            width: (Double(hexes.columns) * Self.hexWidth).rounded(),
            height: (Double(hexes.rows) * 1.5 * Self.hexRadius).rounded()
        )
    }

    var reliefShare: Double {
        let factor = switch scale {
        case .world: 0.7
        case .region: 1.0
        case .local: 0.9
        case .battlefield: 0.8
        }
        return relief.share * kind.reliefFactor * factor
    }

    /// How many map points are a meter; 0 for a region, whose distances the game master decides.
    var pixelsPerMeter: Double {
        scale == .battlefield ? Self.hexWidth / MapLandscapeScale.battlefieldHexMeters : 0
    }
}
