// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

/// Doors that open and close, and the editor that colours only the type it draws.
@Suite("Map doors")
struct MapDoorTests {
    /// A door 100 long and 10 thick along the x axis.
    private static func door(isOpen: Bool = false) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 10), CGPoint(x: 0, y: 10)],
            roomType: .door, isShown: isOpen
        )
    }

    @Test("A door knows its width, its thickness, its hinge and its latch")
    func shape() throws {
        let shape = try #require(MapDoorShape(coordinates: Self.door().coordinates))
        #expect(shape.length == 100)
        #expect(shape.thickness == 10)
        #expect(shape.center == CGPoint(x: 50, y: 5))
        #expect(shape.hinge == CGPoint(x: 0, y: 5))
        #expect(shape.latch == CGPoint(x: 100, y: 5))
    }

    /// A door 100 long from `x`, drawn from left to right or the other way round.
    private static func door(at x: CGFloat, reversed: Bool = false, y: CGFloat = 0) -> MapEntryModel {
        var corners = [CGPoint(x: x, y: y), CGPoint(x: x + 100, y: y), CGPoint(x: x + 100, y: y + 10), CGPoint(x: x, y: y + 10)]
        if reversed { corners = [corners[1], corners[0], corners[3], corners[2]] }
        return MapEntryModel(id: UUID(), name: "", content: "", coordinates: corners, roomType: .door, isShown: true)
    }

    @Test("The two halves of a double door turn on their outer ends and swing to the same side, whichever way each is drawn", arguments: [false, true])
    func doubleDoor(secondReversed: Bool) throws {
        let left = Self.door(at: 0)
        let right = Self.door(at: 100, reversed: secondReversed)
        let hinges = MapDoorShape.hinges(of: [left, right])
        let leftHinge = try #require(hinges[left.id])
        let rightHinge = try #require(hinges[right.id])
        let first = try #require(MapDoorShape(coordinates: left.coordinates, hinge: leftHinge))
        let second = try #require(MapDoorShape(coordinates: right.coordinates, hinge: rightHinge))
        #expect(first.hinge == CGPoint(x: 0, y: 5), "the left leaf turns on the left end")
        #expect(second.hinge == CGPoint(x: 200, y: 5), "the right leaf turns on the right end, not in the middle")
        #expect(first.openTip.y == second.openTip.y, "both leaves swing to the same side")
        #expect(first.openTip.y != 5)
        // The open leaves stand at the ends of the opening, 100 apart from the outside edge.
        let leaves = [left, right].map { MapDoorShape.outline(of: $0, hinge: hinges[$0.id] ?? .natural) }
        #expect(leaves[0].map(\.x).max() ?? 0 < 20)
        #expect(leaves[1].map(\.x).min() ?? 0 > 180)
    }

    @Test("A door on its own, or beside one that is not in line, keeps its hinge")
    func singleDoors() {
        let alone = Self.door(at: 0)
        #expect(MapDoorShape.hinges(of: [alone]).isEmpty)
        #expect(MapDoorShape.hinges(of: [alone, Self.door(at: 100, y: 60)]).isEmpty, "in another wall")
        #expect(MapDoorShape.hinges(of: [alone, Self.door(at: 400)]).isEmpty, "far along the same wall")
    }

    @Test("Three doors in a row make one pair at most for each door")
    func aDoorIsPairedOnce() {
        let doors = [Self.door(at: 0), Self.door(at: 100), Self.door(at: 200)]
        let hinges = MapDoorShape.hinges(of: doors)
        #expect(hinges.count == 2)
    }

    @Test("The shape of a door lying the other way is found as well")
    func turnedShape() throws {
        let turned = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 80), CGPoint(x: 0, y: 80)]
        let shape = try #require(MapDoorShape(coordinates: turned))
        #expect(shape.length == 80)
        #expect(shape.thickness == 10)
        #expect(abs(shape.along.dx) < 0.0001 && abs(abs(shape.along.dy) - 1) < 0.0001)
    }

    @Test("An outline that is no rectangle has no shape")
    func noShape() {
        #expect(MapDoorShape(coordinates: []) == nil)
        #expect(MapDoorShape(coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 2)]) == nil)
        #expect(MapDoorShape(coordinates: Array(repeating: .zero, count: 4)) == nil)
    }

    @Test("The open leaf is as long as the door, stands across the wall, and hangs on the hinge")
    func openLeaf() throws {
        let shape = try #require(MapDoorShape(coordinates: Self.door().coordinates))
        let tip = shape.openTip
        #expect(abs(hypot(tip.x - shape.hinge.x, tip.y - shape.hinge.y) - shape.length) < 0.0001)
        // A quarter turn: the leaf is perpendicular to the closed door.
        let leaf = CGVector(dx: tip.x - shape.hinge.x, dy: tip.y - shape.hinge.y)
        #expect(abs(leaf.dx * shape.along.dx + leaf.dy * shape.along.dy) < 0.0001)

        let outline = shape.openOutline()
        #expect(outline.count == 4)
        let closed = shape.closedOutline()
        #expect(closed.count == 4)
        #expect(outline != closed)
        // The leaf's outline reaches the tip's side of the wall; the closed one stays inside the wall.
        #expect(outline.map(\.y).max()! > 90)
        #expect(closed.map(\.y).max()! <= 10.0001)
    }

    @Test("An open door outlines as its leaf, a closed one and everything else as themselves")
    func outlineFollowsTheState() {
        let closed = Self.door()
        let open = Self.door(isOpen: true)
        #expect(MapDoorShape.outline(of: closed) == closed.coordinates)
        #expect(MapDoorShape.outline(of: open) != open.coordinates)
        var wall = open
        wall.roomType = .wall
        #expect(MapDoorShape.outline(of: wall) == wall.coordinates)
    }

    @Test("Only a shown door is open")
    func openDoorFlag() {
        #expect(!Self.door().isOpenDoor)
        #expect(Self.door(isOpen: true).isOpenDoor)
        var room = Self.door(isOpen: true)
        room.roomType = .room
        #expect(!room.isOpenDoor)
    }

    @Test("Toggling a door opens and closes it, and the room around is not touched")
    @MainActor
    func toggling() {
        let door = Self.door()
        let room = MapEntryModel(id: UUID(), name: "Room", content: "", coordinates: [CGPoint(x: -50, y: -50), CGPoint(x: 150, y: -50), CGPoint(x: 150, y: 60), CGPoint(x: -50, y: 60)])
        let map = MapModel(id: UUID(), name: "Map", entries: [room, door])
        map.toggle(door.id)
        #expect(map.entries.first { $0.id == door.id }?.isOpenDoor == true)
        #expect(map.entries.first { $0.id == room.id }?.isShown == false)
        map.toggle(door.id)
        #expect(map.entries.first { $0.id == door.id }?.isOpenDoor == false)
    }

    @Test("A door is no fog: players see a point in a closed door")
    @MainActor
    func doorIsNoFog() {
        let door = Self.door()
        let map = MapModel(id: UUID(), name: "Map", entries: [door])
        #expect(!map.isLocationHiddenForPlayers(CGPoint(x: 50, y: 5)))
    }

    @Test("An open door survives being saved and sent as JSON")
    @MainActor
    func survivesCoding() throws {
        let open = Self.door(isOpen: true)
        let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONEncoder().encode(open))
        #expect(decoded.isOpenDoor)
        #expect(decoded.isSame(open))
        var closed = open
        closed.isShown = false
        #expect(!decoded.isSame(closed))
    }

    // MARK: - The picture of a saved map has no doors

    @Test("The picture of a saved map has no doors, the preview has")
    @MainActor
    func pictureHasNoDoorsWhenSaved() throws {
        var settings = MapGeneratorSettings()
        settings.seed = 3
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        var saved = result.picture
        saved.showsDoors = false
        #expect(result.picture.showsDoors)
        let preview = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture))
        let withoutDoors = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: saved))
        #expect(preview != withoutDoors)
    }

    // MARK: - The editor colours only the type it draws

    @Test("Without a type being drawn every type keeps its colour")
    func everyTypeHighlightedWithoutDrawing() {
        for type in MapRoomType.allCases {
            #expect(type.isHighlighted(by: nil))
            #expect(type.editorColor(highlighting: nil) == type.editorColor)
        }
    }

    @Test("Only the drawn type keeps its colour, the others are grey", arguments: [MapRoomType.wall, .door, .window, .fill, .furniture])
    func onlyTheDrawnTypeIsColoured(_ drawn: MapRoomType) {
        for type in MapRoomType.allCases {
            if type == drawn {
                #expect(type.isHighlighted(by: drawn))
                #expect(type.editorColor(highlighting: drawn) == type.editorColor)
            } else if !(type == .hexGrid && drawn == .room) {
                #expect(!type.isHighlighted(by: drawn))
                #expect(type.editorColor(highlighting: drawn) == Color.gray)
            }
        }
    }

    @Test("A hex cell counts as a room")
    func hexIsRoom() {
        #expect(MapRoomType.hexGrid.isHighlighted(by: .room))
        #expect(MapRoomType.room.isHighlighted(by: .hexGrid))
        #expect(!MapRoomType.wall.isHighlighted(by: .room))
    }
}
