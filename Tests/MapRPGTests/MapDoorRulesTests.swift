// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

/// Co-Master game: the rooms a door leads into, and doors that stay shut while a room next to them holds living creatures.
@Suite("Map door rules")
struct MapDoorRulesTests {
    private static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }

    private static func room(_ x: CGFloat, shown: Bool = false) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "", content: "", coordinates: rect(x, 0, 100, 100), isShown: shown)
    }

    /// A door on the wall at x = 100, between a room from 0 and a room from 100.
    private static func door() -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "", content: "", coordinates: rect(95, 40, 10, 20), roomType: .door)
    }

    private static func creature(at point: CGPoint, dead: Bool = false, isPlayer: Bool = false) -> MapPinModel {
        MapPinModel(id: UUID(), name: "Goblin", characterId: UUID(), location: point, isPlayer: isPlayer, isDead: dead)
    }

    @Test("A door touches the rooms on both of its sides and no others")
    func touching() {
        let a = Self.room(0), b = Self.room(100), far = Self.room(500)
        let rooms = MapDoorRules.rooms(touching: Self.door(), in: [a, b, far])
        #expect(Set(rooms.map(\.id)) == [a.id, b.id])
    }

    @Test("Walls, fills and other doors are no rooms")
    func onlyRooms() {
        let wall = MapEntryModel(id: UUID(), name: "", content: "", coordinates: Self.rect(90, 0, 20, 100), roomType: .wall)
        let fill = MapEntryModel(id: UUID(), name: "", content: "", coordinates: Self.rect(0, 0, 200, 100), roomType: .fill)
        #expect(MapDoorRules.rooms(touching: Self.door(), in: [wall, fill]).isEmpty)
        #expect(MapDoorRules.rooms(touching: Self.room(0), in: [Self.room(0)]).isEmpty, "a room is no door")
    }

    @Test("Opening a door shows the hidden room behind it, not the one the party stands in")
    func roomsBehind() {
        let here = Self.room(0, shown: true), behind = Self.room(100)
        let result = MapDoorRules.roomsBehind(Self.door(), in: [here, behind])
        #expect(result.map(\.id) == [behind.id])
    }

    @Test("Living creatures of a room: players, dead ones and pins in other rooms do not count")
    func livingCreatures() {
        let room = Self.room(0)
        let alive = Self.creature(at: CGPoint(x: 50, y: 50))
        let pins = [
            alive,
            Self.creature(at: CGPoint(x: 20, y: 20), dead: true),
            Self.creature(at: CGPoint(x: 30, y: 30), isPlayer: true),
            Self.creature(at: CGPoint(x: 150, y: 50)),
            MapPinModel(id: UUID(), name: "Note", location: CGPoint(x: 40, y: 40))
        ]
        #expect(MapDoorRules.livingCreatures(in: room, pins: pins).map(\.id) == [alive.id])
    }

    @Test("A shown room with a living creature locks the door; a cleared or a hidden room does not")
    func locking() {
        let shown = Self.room(0, shown: true), hidden = Self.room(100)
        let monster = Self.creature(at: CGPoint(x: 50, y: 50))
        let door = Self.door()
        #expect(MapDoorRules.lockingRoom(of: door, in: [shown, hidden], pins: [monster])?.id == shown.id)
        var dead = monster
        dead.isDead = true
        #expect(MapDoorRules.lockingRoom(of: door, in: [shown, hidden], pins: [dead]) == nil, "cleared")
        let monsterBehind = Self.creature(at: CGPoint(x: 150, y: 50))
        #expect(MapDoorRules.lockingRoom(of: door, in: [shown, hidden], pins: [monsterBehind]) == nil, "not met yet")
        #expect(MapDoorRules.lockingRoom(of: door, in: [shown, hidden], pins: [monster], sneaked: [shown.id]) == nil, "asleep")
    }

    @Test("A hidden creature in a shown room still locks the door")
    func hiddenCreatureLocks() {
        let shown = Self.room(0, shown: true)
        var monster = Self.creature(at: CGPoint(x: 50, y: 50))
        monster.isShown = false
        #expect(MapDoorRules.lockingRoom(of: Self.door(), in: [shown], pins: [monster]) != nil)
    }
}
