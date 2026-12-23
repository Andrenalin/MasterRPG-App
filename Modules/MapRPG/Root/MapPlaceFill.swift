// @copyright André Trettin

import Foundation

/// What is put into the rooms of a place when it is saved.
public struct MapPlaceFill: Sendable, Equatable {
    public struct Pin: Sendable, Equatable {
        public var characterId: UUID
        public var count: Int

        public init(characterId: UUID, count: Int) {
            self.characterId = characterId
            self.count = count
        }
    }

    /// Text added at the end of a room's entry, by room id.
    public var roomText: [UUID: String]
    /// Pins standing in a room, not shown to the players, by room id.
    public var pins: [UUID: [Pin]]

    public init(roomText: [UUID: String] = [:], pins: [UUID: [Pin]] = [:]) {
        self.roomText = roomText
        self.pins = pins
    }
}

/// The maps a place was saved as.
public struct MapPlaceSaved: Sendable, Equatable {
    /// One map per floor: the ground floor first.
    public var mapIds: [UUID]
    /// The map each room is on, by room id.
    public var mapOfRoom: [UUID: UUID]
    public var mainMapId: UUID
    /// The names of the maps, by id.
    public var mapNames: [UUID: String] = [:]
    /// The Photos of the maps' pictures, one per floor.
    public var photoIds: [UUID] = []
}
