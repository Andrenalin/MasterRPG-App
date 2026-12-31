// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// A way from a map to another one that the game master takes with a button on it: stairs to another floor, or the way back out
/// of a house or a village.
public struct MapWay: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Stairs, to the room of the other map they end in.
        case stairs(roomId: UUID)
        /// The way back to the map this one was opened from.
        case back
    }

    var kind: Kind
    /// The map the way leads to.
    var mapId: UUID
    /// What the button says.
    public var title: String

    public var id: String { "\(isBack):\(mapId.uuidString)" }

    public var isBack: Bool { kind == .back }

    public var systemImage: String { isBack ? "arrow.uturn.backward" : "stairs" }
}

/// The ways that start at one spot of a map.
public struct MapWayStop: Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Where the buttons stand: above the room, so that the pins in it do not cover them. In map units.
    public var point: CGPoint
    /// Whether the players do not see the room yet.
    public var isHidden: Bool
    public var ways: [MapWay]
}

extension MapModel {
    /// The room the way in from outside leads into, of a generated building, dungeon or cave. A map made before the room was
    /// stored has it as its first number: the rooms are numbered from the way in.
    var entranceRoom: MapEntryModel? {
        guard let record = generation, record.place != nil else { return nil }
        if let id = record.entranceRoomId, let room = entries.first(where: { $0.id == id }) { return room }
        return entries.first { $0.isRoom && $0.name.hasPrefix("1. ") }
    }

    /// Where the way out of a village or city map is; `nil` for any other map.
    var villageWayOut: CGPoint? {
        guard let record = generation, record.settlement != nil else { return nil }
        // A map made before the point was stored has its way out at the bottom.
        let point = record.entrancePoint ?? CGPoint(x: 0.5, y: 0.94)
        return CGPoint(x: point.x * width, y: point.y * height)
    }

    /// The ways of the map: the stairs of its rooms and, where `back` names the map it leads to, the way out.
    ///
    /// - Parameter name: the name of a map of the library, `nil` for one that is not there.
    func wayStops(back: UUID?, name: (UUID) -> String?) -> [MapWayStop] {
        var stops: [MapWayStop] = []
        var positions: [UUID: Int] = [:]

        func add(_ way: MapWay, id: UUID, point: CGPoint, isHidden: Bool) {
            if let index = positions[id] {
                stops[index].ways.append(way)
            } else {
                positions[id] = stops.count
                stops.append(MapWayStop(id: id, point: point, isHidden: isHidden, ways: [way]))
            }
        }

        func top(of room: MapEntryModel) -> CGPoint {
            CGPoint(x: room.xOffset + room.size.width / 2, y: room.yOffset)
        }

        for room in entries where !room.coordinates.isEmpty {
            for destination in MapStairLink.destinations(of: room, leaving: id) {
                guard let target = name(destination.mapId) else { continue }
                let way = MapWay(
                    kind: .stairs(roomId: destination.roomId), mapId: destination.mapId,
                    title: Self.shortName(target, beside: self.name)
                )
                add(way, id: MapDrilldownId.id(room.id, "way"), point: top(of: room), isHidden: !room.isShown)
            }
        }
        if let back, let target = name(back) {
            let way = MapWay(kind: .back, mapId: back, title: String(localized: "Back to \(target)", bundle: .module))
            if let room = entranceRoom {
                add(way, id: MapDrilldownId.id(room.id, "way"), point: top(of: room), isHidden: !room.isShown)
            } else if let point = villageWayOut {
                add(way, id: MapDrilldownId.id(id, "wayOut"), point: point, isHidden: false)
            }
        }
        return stops
    }

    /// "Cellar" for "Old Mill – Cellar" seen from "Old Mill – Ground Floor": the floors of one place share its name.
    static func shortName(_ name: String, beside other: String) -> String {
        let separator = " – "
        guard let mine = other.range(of: separator, options: .backwards),
              let theirs = name.range(of: separator, options: .backwards),
              other[..<mine.lowerBound] == name[..<theirs.lowerBound] else { return name }
        return String(name[theirs.upperBound...])
    }
}
