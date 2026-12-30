// @copyright André Trettin

import CoreGraphics
import Foundation

// The questions "New Village or City from Generator…" asks, and the answers it keeps.

enum MapSettlementKind: String, CaseIterable, Identifiable, Codable, Sendable {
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
enum MapSettlementLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Winding roads with lanes branching off, as a place that grew by itself.
    case grown
    /// A web of narrow, crooked alleys.
    case tangled
    /// One long winding road with the houses along it.
    case highStreet
    /// Ring streets around the middle with spokes across them; bent out of shape in old places.
    case rings
    /// Straight streets crossing at right angles, of later times only.
    case grid

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .grown: LocalizedStringResource("Grown and Winding", bundle: .module)
        case .tangled: LocalizedStringResource("Tangled Alleys", bundle: .module)
        case .highStreet: LocalizedStringResource("One Long Road", bundle: .module)
        case .rings: LocalizedStringResource("Rings", bundle: .module)
        case .grid: LocalizedStringResource("Planned Grid", bundle: .module)
        }
    }

    /// The layouts a period offers: old places never have a planned grid.
    static func choices(for period: MapPeriod) -> [MapSettlementLayout] {
        period == .fantasy ? allCases.filter { $0 != .grid } : allCases
    }
}

enum MapSettlementLook: String, CaseIterable, Identifiable, Codable, Sendable {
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

enum MapSettlementWater: String, CaseIterable, Identifiable, Codable, Sendable {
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

struct MapSettlementSettings: Equatable, Codable, Sendable {
    var kind = MapSettlementKind.village
    var size = MapLandscapeSize.medium
    var period = MapPeriod.fantasy
    var layout = MapSettlementLayout.grown
    var look = MapSettlementLook.painted
    var water = MapSettlementWater.none
    var hasWall = false
    var hasMarket = true
    var hasFields = true
    var hasParks = true
    /// A crowded quarter of shacks; only a city has one.
    var hasSlums = true
    /// Whether the picture shows the numbers of the places on their buildings.
    var showsNumbers = true
    /// Whether the picture draws dark outlines and ridge lines on the buildings.
    var showsOutlines = true
    var seed: UInt64 = 1
    /// What the game master typed as the name; empty lets the writer or the tables name the place.
    var name = ""
    /// What the game master wants the place to be about. Only the writing model reads it.
    var idea = ""

    /// The layout the streets follow: the chosen one, or the winding one where the period does not have the chosen one.
    var streetLayout: MapSettlementLayout {
        MapSettlementLayout.choices(for: period).contains(layout) ? layout : .grown
    }

    /// Whether there is a quarter of shacks.
    var hasSlumQuarter: Bool {
        hasSlums && kind == .city
    }

    /// How many buildings the place has, when there is room for them.
    var buildingCount: Int {
        // Old places are built closer together.
        period == .fantasy ? plainBuildingCount * 13 / 10 : plainBuildingCount
    }

    private var plainBuildingCount: Int {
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

extension MapSettlementSettings {
    /// A setting added later is missing in the records saved before it: it keeps its default. A record that fails to decode
    /// is dropped whole.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decodeIfPresent(MapSettlementKind.self, forKey: .kind) ?? kind
        size = try values.decodeIfPresent(MapLandscapeSize.self, forKey: .size) ?? size
        period = try values.decodeIfPresent(MapPeriod.self, forKey: .period) ?? period
        layout = try values.decodeIfPresent(MapSettlementLayout.self, forKey: .layout) ?? layout
        look = try values.decodeIfPresent(MapSettlementLook.self, forKey: .look) ?? look
        water = try values.decodeIfPresent(MapSettlementWater.self, forKey: .water) ?? water
        hasWall = try values.decodeIfPresent(Bool.self, forKey: .hasWall) ?? hasWall
        hasMarket = try values.decodeIfPresent(Bool.self, forKey: .hasMarket) ?? hasMarket
        hasFields = try values.decodeIfPresent(Bool.self, forKey: .hasFields) ?? hasFields
        hasParks = try values.decodeIfPresent(Bool.self, forKey: .hasParks) ?? hasParks
        hasSlums = try values.decodeIfPresent(Bool.self, forKey: .hasSlums) ?? hasSlums
        showsNumbers = try values.decodeIfPresent(Bool.self, forKey: .showsNumbers) ?? showsNumbers
        showsOutlines = try values.decodeIfPresent(Bool.self, forKey: .showsOutlines) ?? showsOutlines
        seed = try values.decodeIfPresent(UInt64.self, forKey: .seed) ?? seed
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? name
        idea = try values.decodeIfPresent(String.self, forKey: .idea) ?? idea
    }
}
