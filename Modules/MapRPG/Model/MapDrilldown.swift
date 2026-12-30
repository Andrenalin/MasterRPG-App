// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// A hex of a landscape, by its column and row.
struct MapHexCell: Hashable, Sendable {
    var column: Int
    var row: Int

    init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }

    /// The hex a cell of the grid is. Read from the side of its box that no edge of the map has cut off.
    init(of corners: [CGPoint], radius: Double) {
        let box = MapDrilldown.box(of: corners)
        let width = 3.0.squareRoot() * radius
        guard radius > 0 else {
            self.init(column: 0, row: 0)
            return
        }
        // `MapHexGridGeometry` places a cell by its upper left corner: half a radius below its top, a hex above its bottom.
        let y = box.minY > 0 ? box.minY + radius / 2 : box.maxY - 1.5 * radius
        let x = box.minX > 0 ? box.minX : box.maxX - width
        // A crafted map can hold a radius near zero or corners far off: the cell stays a number that can be counted with.
        func whole(_ value: Double) -> Int {
            value.isFinite ? Int(min(max(value.rounded(), -1_000_000), 1_000_000)) : 0
        }
        let row = whole(y / (1.5 * radius))
        // Every second row lies half a hex to the left.
        let shift = row % 2 == 0 ? 0 : width / 2
        self.init(column: whole((x + shift) / width), row: row)
    }

    func moved(columns: Int, rows: Int) -> MapHexCell {
        MapHexCell(column: column + columns, row: row + rows)
    }

    /// The hexes from one map of a landscape to the next.
    static func step(for size: MapLandscapeSize) -> (columns: Int, rows: Int) {
        (size.hexes.columns - MapLandscapeInheritance.sharedHexes, size.hexes.rows - MapLandscapeInheritance.sharedHexes)
    }
}

/// What can be opened from a room or a hex of a map.
enum MapDrilldownTarget: Hashable, Sendable {
    /// The village or town of a landscape.
    case village(entryId: UUID)
    /// An important building of a village or city.
    case building(entryId: UUID)
    /// The closer look at a hex, counted over the whole landscape.
    case area(entryId: UUID, cell: MapHexCell)
    /// A frame drawn on a map.
    case frame(MapAreaFrame)

    var isFrame: Bool {
        if case .frame = self { true } else { false }
    }

    var entryId: UUID {
        switch self {
        case let .village(entryId), let .building(entryId), let .area(entryId, _): entryId
        case let .frame(frame): frame.id
        }
    }

    /// The key a map linked to this spot by hand is stored under.
    @MainActor
    func spot(on map: MapModel) -> String {
        switch self {
        case let .village(entryId):
            "village:\(MapDrilldown.anchorId(of: entryId, on: map).uuidString)"
        case let .building(entryId):
            "room:\(entryId.uuidString)"
        case let .area(_, cell):
            "hex:\(cell.column):\(cell.row)"
        case let .frame(frame):
            frame.spot
        }
    }
}

/// Where a landscape goes on.
enum MapDirection: CaseIterable, Hashable, Sendable {
    case north, east, south, west

    var offset: (x: Int, y: Int) {
        switch self {
        case .north: (0, -1)
        case .east: (1, 0)
        case .south: (0, 1)
        case .west: (-1, 0)
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .north: LocalizedStringResource("Continue North", bundle: .module)
        case .east: LocalizedStringResource("Continue East", bundle: .module)
        case .south: LocalizedStringResource("Continue South", bundle: .module)
        case .west: LocalizedStringResource("Continue West", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .north: "arrow.up"
        case .east: "arrow.right"
        case .south: "arrow.down"
        case .west: "arrow.left"
        }
    }
}

public extension MapModel {
    /// Whether a room or hex offers to open or make a map: a hex, a village or a numbered building.
    func opensMap(from entryId: UUID) -> Bool {
        !MapDrilldown.targets(for: entryId, on: self).isEmpty
    }

    /// The name a place is called by on the map. A landscape's picture has no numbers, so its names lose theirs.
    func placeTitle(of entry: MapEntryModel) -> String {
        let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return category == .landscape ? MapDrilldown.unnumbered(name) : name
    }
}

/// Which maps are opened from a map, and under which ids.
enum MapDrilldown {
    /// How near the edge a player pin has to be for the game master to be offered the next map, in hexes.
    static let edgeHexes = 2.0

    static func box(of corners: [CGPoint]) -> CGRect {
        guard let first = corners.first else { return .zero }
        return corners.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// The name of a place without the number it wears on the picture.
    static func unnumbered(_ name: String) -> String {
        guard let dot = name.firstIndex(of: "."), name[name.startIndex..<dot].allSatisfy(\.isNumber), dot != name.startIndex else { return name }
        return String(name[name.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
    }

    /// What one hex of a map stands for. A landscape without a record is a battlefield when it has a scale in meters, else a
    /// region; a picture of the game master's own with a hex grid is taken for a world.
    @MainActor
    static func scale(of map: MapModel) -> MapLandscapeScale {
        if let record = map.generation?.landscape { return record.settings.scale }
        if map.pixelsPerMeter > 0 { return .battlefield }
        return map.category == .landscape ? .region : .world
    }

    /// The id of the village of a room of a landscape, the same on every map that shows it.
    @MainActor
    static func anchorId(of entryId: UUID, on map: MapModel) -> UUID {
        map.generation?.landscape?.villages.first { $0.entryId == entryId }?.anchorId ?? entryId
    }

    /// What a long press on a room or hex offers to open; empty for one that is only focused.
    @MainActor
    static func targets(for entryId: UUID, on map: MapModel) -> [MapDrilldownTarget] {
        guard let entry = map.entries.first(where: { $0.id == entryId }), !entry.isFill else { return [] }
        if map.category == .landscape {
            let scale = scale(of: map)
            // A hex of a battlefield is a step: there is nothing closer to see.
            guard scale.child != nil else { return [] }
            // A city of a world is entered through the region around it.
            let opensVillages = scale != .world
            // A landmark is no village: it is only focused.
            let landmarks = Set((map.generation?.landscape?.villages ?? []).filter { $0.landmark != nil }.map(\.entryId))
            guard entry.isHexGrid else {
                return opensVillages && entry.roomType == .room && !landmarks.contains(entry.id) ? [.village(entryId: entry.id)] : []
            }
            let box = box(of: entry.coordinates)
            let middle = CGPoint(x: box.midX, y: box.midY)
            // The villages lie under the hexes.
            let villages = opensVillages ? map.entries
                .filter { !$0.isHexGrid && $0.roomType == .room && !landmarks.contains($0.id) && contains($0.coordinates, middle) }
                .map { MapDrilldownTarget.village(entryId: $0.id) } : []
            return villages + [.area(entryId: entry.id, cell: globalCell(of: entry.coordinates, on: map))]
        }
        // A hex grid on a map of the game master's own, such as a picture of their world.
        if entry.isHexGrid {
            guard map.pixelsPerMeter == 0 else { return [] }
            return [.area(entryId: entry.id, cell: globalCell(of: entry.coordinates, on: map))]
        }
        // A village or city: a map of the list with buildings on it. The buildings read out of a picture are no village of
        // their own.
        guard map.category == .map, map.terrain?.buildings?.isEmpty == false, map.terrain?.isFromPicture != true,
              entry.roomType == .room else { return [] }
        if let record = map.generation?.settlement {
            guard let place = record.places.first(where: { $0.entryId == entry.id }),
                  MapSettlementPlaceKind(rawValue: place.kind)?.isOpen != true else { return [] }
        }
        return [.building(entryId: entry.id)]
    }

    static func contains(_ corners: [CGPoint], _ point: CGPoint) -> Bool {
        guard corners.count > 2 else { return false }
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        return path.contains(point)
    }

    @MainActor
    static func globalCell(of corners: [CGPoint], on map: MapModel) -> MapHexCell {
        let radius = map.hexMapScale > 0 ? map.hexMapScale : MapLandscapeSettings.hexRadius
        let cell = MapHexCell(of: corners, radius: radius)
        guard let record = map.generation?.landscape else { return cell }
        let step = MapHexCell.step(for: record.settings.size)
        let tile = tile(of: map)
        return cell.moved(columns: tile.x * step.columns, rows: tile.y * step.rows)
    }

    /// The id of the map a target makes, the same every time.
    @MainActor
    static func mapId(of target: MapDrilldownTarget, on map: MapModel) -> UUID {
        switch target {
        case let .village(entryId):
            return MapDrilldownId.village(anchorId: anchorId(of: entryId, on: map))
        case let .building(entryId):
            return MapDrilldownId.building(mapId: map.id, entryId: entryId)
        case let .area(_, cell):
            return MapDrilldownId.area(worldId: map.generation?.landscape?.worldId ?? map.id, column: cell.column, row: cell.row)
        case let .frame(frame):
            return MapDrilldownId.id(map.id, frame.spot)
        }
    }

    // MARK: - Beside

    /// Whether a map is a landscape that can go on.
    @MainActor
    static func canContinue(_ map: MapModel) -> Bool {
        map.category == .landscape && map.terrain != nil
    }

    /// Where a landscape lies: its world and the map's place in it.
    @MainActor
    static func tile(of map: MapModel) -> (worldId: UUID, x: Int, y: Int) {
        guard let record = map.generation?.landscape else { return (map.id, 0, 0) }
        // A record of a crafted file can hold any number.
        let limit = 1_000_000
        return (record.worldId, min(max(record.tileX, -limit), limit), min(max(record.tileY, -limit), limit))
    }

    @MainActor
    static func mapId(toward direction: MapDirection, from map: MapModel) -> UUID {
        let tile = tile(of: map)
        return MapDrilldownId.tile(worldId: tile.worldId, x: tile.x + direction.offset.x, y: tile.y + direction.offset.y)
    }

    /// The edges a player is within two hexes of.
    @MainActor
    static func edgesReached(on map: MapModel) -> [MapDirection] {
        guard canContinue(map), map.width > 0, map.height > 0 else { return [] }
        let radius = map.hexMapScale > 0 ? map.hexMapScale : MapLandscapeSettings.hexRadius
        let across = edgeHexes * 3.0.squareRoot() * radius
        let down = edgeHexes * 1.5 * radius
        let players = map.mapPins.filter(\.isPlayer).map(\.location)
        return MapDirection.allCases.filter { direction in
            players.contains { point in
                switch direction {
                case .north: point.y <= down
                case .east: point.x >= map.width - across
                case .south: point.y >= map.height - down
                case .west: point.x <= across
                }
            }
        }
    }
}
