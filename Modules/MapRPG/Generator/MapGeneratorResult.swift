// @copyright André Trettin

import CoreGraphics
import Foundation

enum MapGeneratorExitStyle: Equatable, Sendable {
    case door, opening, secret, stairsUp, stairsDown
}

/// A way out of a room, for its description.
struct MapGeneratedExit: Equatable, Sendable {
    /// The room (or, for a corridor, one of the two rooms) it leads to.
    var roomId: UUID
    /// The wall of the room the way is in; `nil` for stairs.
    var side: MapGeneratorSide?
    var style: MapGeneratorExitStyle
}

/// A room, hall, corridor or tunnel of the generated map with its texts.
struct MapGeneratedRoom: Identifiable, Equatable, Sendable {
    var id: UUID
    /// The number on the map; corridors and tunnels have none.
    var number: Int?
    var kind: MapGeneratorKind?
    var story: Int
    /// The name of the room without its number.
    var title: String
    /// What the room looks like.
    var text: String
    var exits: [MapGeneratedExit]

    var isPassage: Bool { kind == nil }
}

/// What the picture of the map shows besides the walls: the numbers, the stairs, the water, the names of the floors.
struct MapGeneratorPicture: Equatable, Sendable {
    var structure: MapGeneratorStructure
    var labels: [UUID: String]
    var stairIds: Set<UUID>
    var waterIds: Set<UUID>
    /// Halls, corridors and tunnels: drawn a little paler than the rooms.
    var passageIds: Set<UUID>
    var storyLabels: [Int: String]
}

/// A generated place: the plan to lay out and draw, and the texts of its rooms.
struct MapGeneratorResult: Equatable, Sendable {
    var settings: MapGeneratorSettings
    var plan: RoomScanPlan
    var rooms: [MapGeneratedRoom]
    var title: String
    var summary: String
    var picture: MapGeneratorPicture
    var pixelsPerMeter: CGFloat

    func room(_ id: UUID) -> MapGeneratedRoom? {
        rooms.first { $0.id == id }
    }

    /// The name a room has in the room list: its number and its title.
    func displayName(of room: MapGeneratedRoom) -> String {
        guard let number = room.number else { return passageName(of: room) }
        return "\(number). \(room.title)"
    }

    /// "Corridor 3–5": a corridor or tunnel named after the rooms it joins.
    private func passageName(of room: MapGeneratedRoom) -> String {
        let numbers = room.exits.compactMap { self.room($0.roomId)?.number }.sorted()
        guard let first = numbers.first, let last = numbers.last, first != last else { return room.title }
        return "\(room.title) \(first)–\(last)"
    }

    /// The text of a room's entry: what it looks like, then where its exits lead.
    func entryContent(of room: MapGeneratedRoom) -> String {
        var parts: [String] = []
        if !room.text.isEmpty { parts.append(room.text) }
        if room.isPassage {
            let names = room.exits.compactMap { self.room($0.roomId) }.map { displayName(of: $0) }
            if names.count >= 2 {
                parts.append(String(localized: "Joins \(names[0]) and \(names[1]).", bundle: .module))
            }
        } else if !room.exits.isEmpty {
            let lines = room.exits.compactMap { exit -> String? in
                guard let target = self.room(exit.roomId) else { return nil }
                return exitLine(exit, to: displayName(of: target))
            }
            if !lines.isEmpty {
                parts.append(String(localized: "Exits", bundle: .module) + "\n" + lines.joined(separator: "\n"))
            }
        }
        return parts.joined(separator: "\n\n")
    }

    private func exitLine(_ exit: MapGeneratedExit, to name: String) -> String {
        let way: String = switch exit.style {
        case .stairsUp: String(localized: "Stairs up", bundle: .module)
        case .stairsDown: String(localized: "Stairs down", bundle: .module)
        default: exit.side.map(Self.title(of:)) ?? ""
        }
        let line = way.isEmpty ? name : "\(way): \(name)"
        switch exit.style {
        case .secret: return String(localized: "\(line) (secret door)", bundle: .module)
        case .opening: return String(localized: "\(line) (archway)", bundle: .module)
        default: return line
        }
    }

    private static func title(of side: MapGeneratorSide) -> String {
        switch side {
        case .north: String(localized: "North", bundle: .module)
        case .east: String(localized: "East", bundle: .module)
        case .south: String(localized: "South", bundle: .module)
        case .west: String(localized: "West", bundle: .module)
        }
    }
}
