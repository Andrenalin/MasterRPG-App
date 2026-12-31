// @copyright André Trettin

import CoreGraphics
import CryptoKit
import Foundation

/// The answers of the wizard that made a map, stored on the map, and what a map opened from it needs to know. It holds no
/// story: the words of a village or a building are read from the entries of the map, as the game master left them.
///
/// A new property of a settings type has to be optional, or older records are no longer read.
public struct MapGeneratorRecord: Codable, Equatable, Sendable {
    /// The map this one was opened from; `nil` for a map made from the Map list.
    var parentMapId: UUID?
    /// The code of the language the names were written in.
    var language: String?
    var landscape: MapLandscapeRecord?
    var settlement: MapSettlementRecord?
    var place: MapGeneratorSettings?
    /// The maps the game master linked to spots of this one themselves, by the key of the spot (`MapDrilldownTarget.spot(on:)`).
    var links: [String: UUID]?
    /// The world this map belongs to.
    var world: MapWorldMembership?
    /// The frames drawn on this map that open closer maps. Their links are in `links`.
    var areas: [MapAreaFrame]?
    /// When the frames, links or world were last changed after the map was made: of two copies of a map, the one changed
    /// last has them, so that a removed frame does not come back.
    var editedAt: Date?
    /// The room of a generated building, dungeon or cave the way in from outside leads into.
    var entranceRoomId: UUID?
    /// Where a village or city map is left again, in fractions of its width and height.
    var entrancePoint: CGPoint?

    /// The form the database keeps.
    var storedData: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    init(
        parentMapId: UUID? = nil, language: String? = nil, landscape: MapLandscapeRecord? = nil,
        settlement: MapSettlementRecord? = nil, place: MapGeneratorSettings? = nil, links: [String: UUID]? = nil,
        world: MapWorldMembership? = nil, areas: [MapAreaFrame]? = nil
    ) {
        self.parentMapId = parentMapId
        self.language = language
        self.landscape = landscape
        self.settlement = settlement
        self.place = place
        self.links = links
        self.world = world
        self.areas = areas
    }

    /// `nil` for no data and for data that is not a readable record.
    init?(storedData: Data?) {
        guard let storedData, !storedData.isEmpty,
              let record = try? JSONDecoder().decode(MapGeneratorRecord.self, from: storedData) else { return nil }
        self = record
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        parentMapId = try container.decodeIfPresent(UUID.self, forKey: .parentMapId)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        // A part a newer version wrote in a form this one does not know is left out; the rest is still read.
        landscape = try? container.decodeIfPresent(MapLandscapeRecord.self, forKey: .landscape)
        settlement = try? container.decodeIfPresent(MapSettlementRecord.self, forKey: .settlement)
        place = try? container.decodeIfPresent(MapGeneratorSettings.self, forKey: .place)
        links = try? container.decodeIfPresent([String: UUID].self, forKey: .links)
        world = try? container.decodeIfPresent(MapWorldMembership.self, forKey: .world)
        areas = try? container.decodeIfPresent([MapAreaFrame].self, forKey: .areas)
        editedAt = try? container.decodeIfPresent(Date.self, forKey: .editedAt)
        entranceRoomId = try? container.decodeIfPresent(UUID.self, forKey: .entranceRoomId)
        entrancePoint = try? container.decodeIfPresent(CGPoint.self, forKey: .entrancePoint)
    }

    /// The record of a map two copies of which came together; `local` is the one of this device. What the map was made with
    /// is written once. Frames, links and the world change later: the copy changed last has them, and two that say nothing
    /// about that are put together.
    func merged(local: MapGeneratorRecord) -> MapGeneratorRecord {
        var merged = local
        merged.parentMapId = local.parentMapId ?? parentMapId
        merged.language = local.language ?? language
        merged.landscape = local.landscape ?? landscape
        merged.settlement = local.settlement ?? settlement
        merged.place = local.place ?? place
        merged.entranceRoomId = local.entranceRoomId ?? entranceRoomId
        merged.entrancePoint = local.entrancePoint ?? entrancePoint
        if editedAt != nil || local.editedAt != nil {
            let isLocalNewer = (local.editedAt ?? .distantPast) >= (editedAt ?? .distantPast)
            let (newer, older) = isLocalNewer ? (local, self) : (self, local)
            merged.links = newer.links
            merged.areas = newer.areas
            merged.world = newer.world ?? older.world
            merged.editedAt = newer.editedAt
        } else {
            let links = (links ?? [:]).merging(local.links ?? [:]) { _, local in local }
            merged.links = links.isEmpty ? nil : links
            let localAreas = local.areas ?? []
            let others = (areas ?? []).filter { area in !localAreas.contains { $0.id == area.id } }
            merged.areas = local.areas == nil && areas == nil ? nil : localAreas + others
            merged.world = local.world ?? world
        }
        return merged
    }
}

/// A frame on a map. Zooming into it shows the map linked to it.
struct MapAreaFrame: Codable, Hashable, Sendable, Identifiable {
    var id = UUID()
    /// In fractions of the width and height of the map.
    var rect: CGRect
    /// The map that shows exactly the ground of the frame, as the atlas import made it. A map linked by hand or made in
    /// another way may show more or less than its frame.
    var coveredBy: UUID?

    /// The key its linked map is stored under.
    var spot: String { "area:\(id.uuidString)" }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Where a map of a world is filed, and the Adventure that tells about it.
public struct MapWorldMembership: Codable, Equatable, Sendable {
    /// The Adventure folder of the world.
    public var adventureFolderId: UUID
    /// The Map folder of the world.
    public var mapFolderId: UUID?
    /// The Adventure of this map.
    public var adventureId: UUID

    public init(adventureFolderId: UUID, mapFolderId: UUID?, adventureId: UUID) {
        self.adventureFolderId = adventureFolderId
        self.mapFolderId = mapFolderId
        self.adventureId = adventureId
    }
}

/// How the first map of a landscape turned its noise into ground, so that the maps around it rise alike.
struct MapLandscapeScaling: Codable, Equatable, Sendable {
    /// The lowest noise value and the span from it to the highest.
    var lowest: Double
    var span: Double
    /// The share of the span below which there is water.
    var water: Double
    /// Which way a coast runs, in radians.
    var coastAngle: Double
    /// The middle of the volcano, in canvas points of the first map.
    var crater: CGPoint
}

/// A landscape map: its answers, where it lies, and what runs over it.
struct MapLandscapeRecord: Codable, Equatable, Sendable {
    /// A village or town of the landscape.
    struct Village: Codable, Equatable, Sendable {
        /// The entry of its room on this map.
        var entryId: UUID
        /// The id it keeps on every map that shows it.
        var anchorId: UUID
        /// The middle, in canvas points.
        var center: CGPoint
        var isTown: Bool
        /// The raw value of a `MapLandmarkKind` when it is no settlement. Optional, so that maps saved before are read.
        var landmark: String?

        var settlement: MapLandscapeSettlement {
            MapLandscapeSettlement(center: center, isTown: isTown, landmark: landmark.flatMap(MapLandmarkKind.init))
        }
    }

    var settings: MapLandscapeSettings
    /// The first map of the landscape.
    var worldId: UUID
    /// Where this map lies, in maps east and south of the first.
    var tileX = 0
    var tileY = 0
    var scaling: MapLandscapeScaling
    var courses: [MapLandscapeCourse] = []
    var roads: [[CGPoint]] = []
    var villages: [Village] = []
    /// One bit per sample of the terrain that lies under water, row by row.
    var water: Data?
}

/// A village or city map: its answers and what its rooms are.
struct MapSettlementRecord: Codable, Equatable, Sendable {
    struct Place: Codable, Equatable, Sendable {
        /// The entry of its room.
        var entryId: UUID
        /// The raw value of a `MapSettlementPlaceKind`.
        var kind: String
        /// The floors of its house.
        var floors: Int
    }

    var settings: MapSettlementSettings
    var places: [Place] = []
}

/// The ids of the maps opened from a map. They follow from the spot they are opened at, so nothing has to be written on
/// the parent: the content of a map is not saved while a game runs.
enum MapDrilldownId {
    static func id(_ base: UUID, _ spot: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("\(base.uuidString)|\(spot)".utf8)).prefix(16))
        // A version 5 UUID of the RFC variant.
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// The battlefield map of a hex of a region, by the column and row of the hex in the whole landscape.
    static func area(worldId: UUID, column: Int, row: Int) -> UUID {
        id(worldId, "hex:\(column):\(row)")
    }

    static func village(anchorId: UUID) -> UUID {
        id(anchorId, "village")
    }

    static func building(mapId: UUID, entryId: UUID) -> UUID {
        id(mapId, "room:\(entryId.uuidString)")
    }

    /// The map of a landscape lying `x` maps east and `y` maps south of the first one, which is the first one itself.
    static func tile(worldId: UUID, x: Int, y: Int) -> UUID {
        x == 0 && y == 0 ? worldId : id(worldId, "tile:\(x):\(y)")
    }
}
