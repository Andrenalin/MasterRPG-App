// @copyright André Trettin

import CoreGraphics
import Foundation

/// The rules of a door in a guided (Co-Master) game: which rooms it leads into, and when it stays shut because a room next to
/// it still holds living creatures. Pure, so the rules can be tested without a game.
public enum MapDoorRules {
    /// The rooms a door touches: a room is next to the door when a corner of the door lies in it or within `tolerance` of its
    /// outline. Fills, walls, furniture and hex cells are no rooms.
    /// - Parameter tolerance: in map units; the door's own thickness when `nil`, because a door stands on the wall between two rooms.
    public static func rooms(touching door: MapEntryModel, in entries: [MapEntryModel], tolerance: CGFloat? = nil) -> [MapEntryModel] {
        guard door.roomType == .door, door.coordinates.count >= 3 else { return [] }
        let reach = tolerance ?? MapDoorShape(coordinates: door.coordinates)?.thickness ?? 1
        let corners = door.coordinates + [door.center]
        return entries.filter { entry in
            guard entry.isRoom, !entry.isHexGrid, entry.coordinates.count >= 3 else { return false }
            return corners.contains { MapStructureHitTest.distance(from: $0, to: entry.coordinates) <= reach }
        }
    }

    /// The rooms that opening the door shows: the ones next to it that are still hidden.
    public static func roomsBehind(_ door: MapEntryModel, in entries: [MapEntryModel], tolerance: CGFloat? = nil) -> [MapEntryModel] {
        rooms(touching: door, in: entries, tolerance: tolerance).filter { !$0.isShown }
    }

    /// The creatures standing in `room` that are still alive: pins of a Character that are not players and not dead, shown to the
    /// players or not.
    public static func livingCreatures(in room: MapEntryModel, pins: [MapPinModel]) -> [MapPinModel] {
        pins.filter { isLivingCreature($0) && room.contains($0.location) }
    }

    /// A pin of a Character that is not a player and not dead.
    public static func isLivingCreature(_ pin: MapPinModel) -> Bool {
        !pin.isPlayer && !pin.isDead && pin.characterId != nil
    }

    /// The shown room next to the door that still holds living creatures, `nil` when the door may be passed. A hidden room does
    /// not lock its doors: the party has not met what is in it. A room is cleared when its last creature is dead.
    /// - Parameter sneaked: rooms whose sleeping creatures the party got past; they lock no door.
    public static func lockingRoom(
        of door: MapEntryModel, in entries: [MapEntryModel], pins: [MapPinModel], sneaked: Set<UUID> = [], tolerance: CGFloat? = nil
    ) -> MapEntryModel? {
        lockingRoom(among: rooms(touching: door, in: entries, tolerance: tolerance), pins: pins, sneaked: sneaked)
    }

    /// `lockingRoom(of:in:pins:sneaked:tolerance:)` for the rooms on both sides of any way between them.
    public static func lockingRoom(among rooms: [MapEntryModel], pins: [MapPinModel], sneaked: Set<UUID> = []) -> MapEntryModel? {
        rooms.first { $0.isShown && !sneaked.contains($0.id) && !livingCreatures(in: $0, pins: pins).isEmpty }
    }

    /// The rooms reached from `room` through an archway: they share a stretch of outline with it that no wall, door or window
    /// stands on. An archway has no entry of its own, it is the gap the walls leave. A map without walls or without a scale has
    /// none.
    public static func roomsThroughArchways(
        of room: MapEntryModel, in entries: [MapEntryModel], pixelsPerMeter: CGFloat
    ) -> [MapEntryModel] {
        guard pixelsPerMeter > 0, room.isRoom, !room.isHexGrid, room.coordinates.count >= 3,
              entries.contains(where: { $0.roomType == .wall }) else { return [] }
        // A way is at least this wide: narrower gaps are where two walls do not quite meet.
        let minimumWidth = 0.6 * pixelsPerMeter
        let step = 0.1 * pixelsPerMeter
        // How far apart two outlines, or a sample and a wall, may be and still count as the same line.
        let reach = 0.05 * pixelsPerMeter
        let around = bounds(of: room.coordinates).insetBy(dx: -reach, dy: -reach)
        /// An outline with the box around it, which rules out most points at once.
        func boxed(_ entry: MapEntryModel) -> (id: UUID, area: CGRect, outline: [CGPoint]) {
            (entry.id, bounds(of: entry.coordinates).insetBy(dx: -reach, dy: -reach), entry.coordinates)
        }
        func lies(_ point: CGPoint, on shape: (id: UUID, area: CGRect, outline: [CGPoint])) -> Bool {
            shape.area.contains(point) && MapStructureHitTest.distance(from: point, to: shape.outline) <= reach
        }
        let neighbours = entries
            .filter { $0.isRoom && !$0.isHexGrid && $0.id != room.id && $0.coordinates.count >= 3 }
            .map(boxed)
            .filter { $0.area.intersects(around) }
        guard !neighbours.isEmpty else { return [] }
        let blockers = entries
            .filter { ($0.roomType == .wall || $0.roomType == .door || $0.roomType == .window) && $0.coordinates.count >= 3 }
            .map(boxed)
            .filter { $0.area.intersects(around) }

        // The outline of the room as short pieces: how long each is and which rooms lie open behind it. What stands on a
        // piece is only looked up where a room borders it.
        var samples: [(length: CGFloat, openTo: [UUID])] = []
        for (index, start) in room.coordinates.enumerated() {
            let end = room.coordinates[(index + 1) % room.coordinates.count]
            let length = hypot(end.x - start.x, end.y - start.y)
            guard length > 0 else { continue }
            let count = Int((length / step).rounded(.up))
            for part in 0..<count {
                let share = (CGFloat(part) + 0.5) / CGFloat(count)
                let point = CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
                var openTo = neighbours.filter { lies(point, on: $0) }.map(\.id)
                if !openTo.isEmpty, blockers.contains(where: { lies(point, on: $0) }) { openTo = [] }
                samples.append((length / CGFloat(count), openTo))
            }
        }

        var widths: [UUID: CGFloat] = [:]
        var reached: Set<UUID> = []
        // Twice around, for a way that lies over the first corner.
        for sample in samples + samples {
            widths = Dictionary(uniqueKeysWithValues: sample.openTo.map { ($0, widths[$0, default: 0] + sample.length) })
            reached.formUnion(widths.filter { $0.value >= minimumWidth }.keys)
        }
        return entries.filter { reached.contains($0.id) }
    }

    private static func bounds(of outline: [CGPoint]) -> CGRect {
        let xs = outline.map(\.x), ys = outline.map(\.y)
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }
}
