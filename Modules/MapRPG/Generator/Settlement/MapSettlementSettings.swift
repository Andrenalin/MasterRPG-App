// @copyright André Trettin

import CoreGraphics
import Foundation

// The questions "New Village or City from Generator…" asks, and the answers it keeps.

enum MapSettlementKind: String, CaseIterable, Identifiable, Sendable {
    case village
    case city

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .village: LocalizedStringResource("Village", bundle: .module)
        case .city: LocalizedStringResource("City", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .village: "house"
        case .city: "building.2"
        }
    }
}

/// How the streets run.
enum MapSettlementLayout: String, CaseIterable, Identifiable, Sendable {
    /// Winding roads with lanes branching off, as a place that grew by itself.
    case grown
    /// Straight streets crossing at right angles.
    case grid
    /// Ring streets around the middle with spokes across them.
    case rings

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .grown: LocalizedStringResource("Grown and Winding", bundle: .module)
        case .grid: LocalizedStringResource("Planned Grid", bundle: .module)
        case .rings: LocalizedStringResource("Rings", bundle: .module)
        }
    }
}

enum MapSettlementLook: String, CaseIterable, Identifiable, Sendable {
    case painted
    case parchment
    case plan

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .painted: LocalizedStringResource("Painted", bundle: .module)
        case .parchment: LocalizedStringResource("Parchment Map", bundle: .module)
        case .plan: LocalizedStringResource("Clean Plan", bundle: .module)
        }
    }
}

enum MapSettlementWater: String, CaseIterable, Identifiable, Sendable {
    case none
    case river
    case coast

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .none: LocalizedStringResource("No Water", bundle: .module)
        case .river: LocalizedStringResource("River", bundle: .module)
        case .coast: LocalizedStringResource("Coast with Harbor", bundle: .module)
        }
    }
}

struct MapSettlementSettings: Equatable, Sendable {
    var kind = MapSettlementKind.village
    var size = MapLandscapeSize.medium
    var period = MapPeriod.fantasy
    var layout = MapSettlementLayout.grown
    var look = MapSettlementLook.painted
    var water = MapSettlementWater.none
    var hasWall = false
    var hasMarket = true
    var hasFields = true
    var seed: UInt64 = 1
    /// What the game master typed as the name; empty lets the writer or the tables name the place.
    var name = ""
    /// What the game master wants the place to be about. Only the writing model reads it.
    var idea = ""

    /// How many buildings the place has, when there is room for them.
    var buildingCount: Int {
        switch (kind, size) {
        case (.village, .small): 16
        case (.village, .medium): 32
        case (.village, .large): 55
        case (.village, .huge): 85
        case (.city, .small): 110
        case (.city, .medium): 220
        case (.city, .large): 360
        case (.city, .huge): 550
        }
    }

    /// The canvas the picture and the terrain cover.
    var canvasSize: CGSize {
        switch (kind, size) {
        case (.village, .small): CGSize(width: 1600, height: 1200)
        case (.village, .medium): CGSize(width: 2000, height: 1500)
        case (.village, .large): CGSize(width: 2400, height: 1800)
        case (.village, .huge): CGSize(width: 2800, height: 2100)
        case (.city, .small): CGSize(width: 2400, height: 1800)
        case (.city, .medium): CGSize(width: 2800, height: 2100)
        case (.city, .large): CGSize(width: 3200, height: 2400)
        case (.city, .huge): CGSize(width: 3600, height: 2700)
        }
    }

    var pixelsPerMeter: Double {
        switch (kind, size) {
        case (.village, .small): 10
        case (.village, .medium): 9
        case (.village, .large): 8
        case (.village, .huge): 7
        case (.city, .small): 6
        case (.city, .medium): 5
        case (.city, .large): 4.5
        case (.city, .huge): 4
        }
    }
}
