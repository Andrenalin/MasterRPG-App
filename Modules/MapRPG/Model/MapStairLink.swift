// @copyright André Trettin

import CoreRPG
import Foundation

/// Where a staircase leads. The generator writes a link to the stairs of the other floor into the entry of a staircase room
/// (`RPG://map/0/<map>/<room>`); a guided game reads it back to load the next floor.
public enum MapStairLink {
    public struct Destination: Equatable, Sendable {
        public var mapId: UUID
        public var roomId: UUID
    }

    /// The first link in `content` to a room of another map than `mapId`; `nil` when the room is no staircase.
    public static func destination(in content: String, leaving mapId: UUID) -> Destination? {
        destinations(in: content, leaving: mapId).first
    }

    /// Every room of another map `content` links to, each once: the stairs of a floor between two others lead up and down.
    public static func destinations(in content: String, leaving mapId: UUID) -> [Destination] {
        var found: [Destination] = []
        for match in content.matches(of: LinkBuilder.markdownLinkPattern) {
            let parts = String(match.output.target).split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            // "RPG:", token, link number, map, room (and a command after them)
            guard parts.count >= 5, parts[0].caseInsensitiveCompare(URL.appScheme + ":") == .orderedSame,
                  parts[1] == NetworkModules.map.token,
                  let target = UUID(uuidString: parts[3]), let room = UUID(uuidString: parts[4]),
                  target != mapId else { continue }
            let destination = Destination(mapId: target, roomId: room)
            if !found.contains(destination) { found.append(destination) }
        }
        return found
    }

    /// The stairs of `room`, `nil` for a room that is no staircase.
    public static func destination(of room: MapEntryModel, leaving mapId: UUID) -> Destination? {
        destinations(of: room, leaving: mapId).first
    }

    /// All the stairs of `room`.
    public static func destinations(of room: MapEntryModel, leaving mapId: UUID) -> [Destination] {
        guard room.isRoom else { return [] }
        return destinations(in: room.content, leaving: mapId)
    }
}
