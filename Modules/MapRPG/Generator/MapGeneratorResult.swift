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

/// The way in from outside, which one room of the place holds.
struct MapGeneratedEntrance: Equatable, Sendable {
    var style: MapGeneratorEntranceStyle
    var side: MapGeneratorSide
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
    /// The way in from outside, when it is in this room.
    var entrance: MapGeneratedEntrance?
    /// How high the ceiling is, in meters.
    var ceiling: Double?
    /// The furniture that stands in the room, one entry per piece.
    var furniture: [MapFurnitureKind] = []
    /// The small things that lie in it and on its furniture, as a list in one line; empty when there are none.
    var inventory = ""

    var isPassage: Bool { kind == nil }
}

/// What the picture of the map shows besides the walls: the numbers, the stairs, the water, the names of the floors.
struct MapGeneratorPicture: Equatable, Sendable {
    var structure: MapGeneratorStructure
    var labels: [UUID: String]
    var stairIds: Set<UUID>
    /// Which way each staircase leads and where one steps onto it.
    var stairs: [UUID: MapGeneratedStair] = [:]
    var waterIds: Set<UUID>
    /// Halls, corridors and tunnels: drawn a little paler than the rooms.
    var passageIds: Set<UUID>
    var floorTextures: [UUID: MapGeneratorFloorTexture]
    var showsGrid: Bool
    var storyLabels: [Int: String]
    /// Whether the doors are in the picture. The picture of a saved map has none: the map draws its doors, open or closed.
    var showsDoors = true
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

    /// The floors of the place, in the order of their maps: the ground floor, the floors above it, then the cellars.
    var stories: [Int] {
        Set(rooms.map(\.story)).sorted { Self.floorOrder($0) < Self.floorOrder($1) }
    }

    /// Sorts floors the way they are listed: the ground floor first, the cellars last.
    static func floorOrder(_ story: Int) -> Int {
        story < 0 ? 1000 - story : story
    }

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
    /// - Parameter links: The text that stands for a room of another map, a link to it, by room id: a staircase leads there.
    func entryContent(of room: MapGeneratedRoom, links: [UUID: String] = [:]) -> String {
        var parts: [String] = []
        if !room.text.isEmpty { parts.append(room.text) }
        if !room.inventory.isEmpty { parts.append(MapGeneratorLanguage.text("Inventory") + ": " + room.inventory) }
        if let entrance = room.entrance { parts.append(entranceLine(of: entrance)) }
        if let ceiling = room.ceiling { parts.append(ceilingLine(of: ceiling)) }
        if room.isPassage {
            let names = room.exits.compactMap { self.room($0.roomId) }.map { displayName(of: $0) }
            if names.count >= 2 {
                parts.append(MapGeneratorLanguage.text("Joins \(names[0]) and \(names[1])."))
            }
        } else if room.kind == .sealedChamber {
            parts.append(MapGeneratorLanguage.text("No door leads here: only a broken wall, a tunnel or magic gets one in."))
        } else if !room.exits.isEmpty {
            let lines = room.exits.compactMap { exit -> String? in
                guard let target = self.room(exit.roomId) else { return nil }
                return exitLine(exit, to: links[exit.roomId] ?? displayName(of: target))
            }
            if !lines.isEmpty {
                parts.append(MapGeneratorLanguage.text("Exits") + "\n" + lines.joined(separator: "\n"))
            }
        }
        return parts.joined(separator: "\n\n")
    }

    /// "Ceiling height: 2.5 m."
    private func ceilingLine(of ceiling: Double) -> String {
        let locale = MapGeneratorLanguage.locale
        let height = Measurement(value: ceiling, unit: UnitLength.meters).formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...1)).locale(locale)
            )
            .locale(locale)
        )
        return MapGeneratorLanguage.text("Ceiling height: \(height).")
    }

    /// "Way in from outside: a door (West)."
    private func entranceLine(of entrance: MapGeneratedEntrance) -> String {
        let side = Self.title(of: entrance.side)
        switch entrance.style {
        case .door: return MapGeneratorLanguage.text("Way in from outside: a door (\(side)).")
        case .gate: return MapGeneratorLanguage.text("Way in from outside: a gate (\(side)).")
        case .terrace: return MapGeneratorLanguage.text("Way in from outside: the open terrace (\(side)).")
        case .stairs: return MapGeneratorLanguage.text("Way in from outside: steps up to the surface (\(side)).")
        case .tunnel: return MapGeneratorLanguage.text("Way in from outside: a tunnel through the rock (\(side)).")
        case .opening: return MapGeneratorLanguage.text("Way in from outside: an opening in the rock (\(side)).")
        }
    }

    private func exitLine(_ exit: MapGeneratedExit, to name: String) -> String {
        let way: String = switch exit.style {
        case .stairsUp: MapGeneratorLanguage.text("Stairs up")
        case .stairsDown: MapGeneratorLanguage.text("Stairs down")
        default: exit.side.map(Self.title(of:)) ?? ""
        }
        let line = way.isEmpty ? name : "\(way): \(name)"
        switch exit.style {
        case .secret: return MapGeneratorLanguage.text("\(line) (secret door)")
        case .opening: return MapGeneratorLanguage.text("\(line) (archway)")
        default: return line
        }
    }

    private static func title(of side: MapGeneratorSide) -> String {
        switch side {
        case .north: MapGeneratorLanguage.text("North")
        case .east: MapGeneratorLanguage.text("East")
        case .south: MapGeneratorLanguage.text("South")
        case .west: MapGeneratorLanguage.text("West")
        }
    }
}
