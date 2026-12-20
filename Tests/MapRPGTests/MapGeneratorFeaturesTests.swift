// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI
import GeneratorRPG
import Testing
import simd

@testable import MapRPG

/// The second round of the generator: more furniture and an inventory for every room, stairs with steps, and chambers that no
/// door leads to.
@Suite("Map generator features")
struct MapGeneratorFeaturesTests {
    private static func settings(
        _ structure: MapGeneratorStructure, _ purpose: MapGeneratorPurpose, rooms: Int, floors: Int = 1, seed: UInt64
    ) -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = structure
        settings.purpose = purpose
        settings.roomCount = rooms
        settings.floors = floors
        settings.seed = seed
        return settings
    }

    private static var buildings: [MapGeneratorSettings] {
        MapGeneratorPurpose.purposes(for: .building).enumerated().flatMap { index, purpose in
            [8, 16].map { settings(.building, purpose, rooms: $0, floors: $0 > 10 ? 2 : 1, seed: 700 + UInt64(index * 10 + $0)) }
        }
    }

    private static var dungeons: [MapGeneratorSettings] {
        MapGeneratorPurpose.purposes(for: .dungeon).enumerated().flatMap { index, purpose in
            [10, 24].map { settings(.dungeon, purpose, rooms: $0, floors: $0 > 10 ? 2 : 1, seed: 900 + UInt64(index * 10 + $0)) }
        }
    }

    // MARK: - Furniture

    @Test("Every kind of furniture has a size, parts inside it and a name", arguments: MapFurnitureKind.allCases)
    func everyKindIsComplete(_ kind: MapFurnitureKind) {
        let size = kind.nominalSize
        #expect(size.width > 0 && size.depth > 0 && size.height > 0)
        #expect(!kind.parts.isEmpty)
        for part in kind.parts {
            #expect(part.minX >= -size.width / 2 - 0.001 && part.maxX <= size.width / 2 + 0.001, "\(kind) part is wider than the piece")
            #expect(part.minY >= -size.depth / 2 - 0.001 && part.maxY <= size.depth / 2 + 0.001, "\(kind) part is deeper than the piece")
            #expect(part.top > part.base, "\(kind) has a part without height")
            #expect(part.top <= size.height + 0.001, "\(kind) part is higher than the piece")
        }
        #expect(!String(localized: kind.title).isEmpty)
        #expect(!kind.symbolName.isEmpty)
    }

    @Test("The raw values of the first kinds never change, they are saved")
    func rawValuesAreStable() {
        #expect(MapFurnitureKind.throne.rawValue == 12)
        #expect(MapFurnitureKind.carpet.rawValue == 13)
        #expect(MapFurnitureKind.allCases.map(\.rawValue) == Array(1...MapFurnitureKind.allCases.count))
    }

    @Test("A carpet is flat, the other kinds are not")
    func onlyTheCarpetIsFlat() {
        #expect(MapFurnitureKind.allCases.filter(\.isFlat) == [.carpet])
    }

    @Test("Buildings get the new pieces: carpets, cupboards, shelves, fireplaces, a stove, toilets, tubs")
    func buildingsGetTheNewPieces() {
        var kinds = Set<MapFurnitureKind>()
        for settings in Self.buildings {
            kinds.formUnion(MapGeneratorBuilder.generate(settings).plan.furniture.map(\.kind))
        }
        for kind in [MapFurnitureKind.carpet, .cupboard, .shelf, .fireplace, .stove, .toilet, .bathtub, .washstand] {
            #expect(kinds.contains(kind), "no \(kind) in any sample")
        }
    }

    @Test("A carpet lies in its room and is as flat as it should be", arguments: buildings)
    func carpetsLieInTheirRoom(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        for carpet in result.plan.furniture where carpet.kind == .carpet {
            #expect(carpet.height == Float(MapFurnitureKind.carpet.nominalSize.height))
            let room = result.plan.rooms.first { $0.story == carpet.story && RoomScanGeometry.contains($0.outline, point: carpet.center) }
            #expect(room != nil)
            #expect(carpet.texture == .carpet)
        }
    }

    @Test("A room that has furniture has an inventory that names things the furniture can hold", arguments: buildings)
    func roomsHaveAnInventory(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        for room in result.rooms where !room.furniture.isEmpty {
            let holdsSomething = room.furniture.contains { ![.chair, .bench, .carpet, .toilet, .step].contains($0) }
            if holdsSomething { #expect(!room.inventory.isEmpty, "\(room.title) has no inventory") }
            #expect(!result.entryContent(of: room).isEmpty)
            if !room.inventory.isEmpty {
                #expect(result.entryContent(of: room).contains(room.inventory))
            }
        }
        #expect(result.rooms.contains { !$0.inventory.isEmpty })
    }

    @Test("The inventory is the same for the same seed and says nothing of chairs")
    func inventoryIsDeterministic() {
        let settings = Self.settings(.building, .manor, rooms: 14, floors: 2, seed: 31)
        let first = MapGeneratorBuilder.generate(settings)
        let second = MapGeneratorBuilder.generate(settings)
        #expect(first.rooms.map(\.inventory) == second.rooms.map(\.inventory))

        var random = MapGeneratorRandom(seed: 1)
        #expect(MapGeneratorTexts.inventory(of: [.chair, .bench, .carpet], settings: settings, random: &random).isEmpty)
        random = MapGeneratorRandom(seed: 1)
        let chests = MapGeneratorTexts.inventory(of: [.chest, .chest, .barrel], settings: settings, random: &random)
        #expect(!chests.isEmpty)
        #expect(chests.first?.isUppercase == true)
    }

    @Test("An inventory does not change the layout or the furniture")
    func inventoryLeavesTheLayoutAlone() {
        var settings = Self.settings(.building, .tavern, rooms: 12, seed: 77)
        let furnished = MapGeneratorBuilder.generate(settings)
        let again = MapGeneratorBuilder.generate(settings)
        #expect(furnished.plan == again.plan)
        settings.furnishes = false
        let bare = MapGeneratorBuilder.generate(settings)
        #expect(furnished.plan.rooms == bare.plan.rooms)
        #expect(bare.rooms.allSatisfy { $0.inventory.isEmpty && $0.furniture.isEmpty })
    }

    @Test("The room request for the writing model lists the furniture of each room")
    func writerRequestListsFurniture() {
        let result = MapGeneratorBuilder.generate(Self.settings(.building, .house, rooms: 8, seed: 5))
        let request = result.writerRequest(language: "English")
        #expect(request.rooms.contains { !$0.furniture.isEmpty })
        for room in request.rooms {
            for entry in room.furniture { #expect(entry.first?.isNumber == true) }
        }
        #expect([MapFurnitureKind.bed, .bed, .chest].countedEnglishNames == ["2 beds", "1 chest"])
    }

    @Test("A written inventory replaces the offline one, and an empty one keeps it")
    func writtenInventoryReplacesTheOfflineOne() throws {
        var result = MapGeneratorBuilder.generate(Self.settings(.building, .manor, rooms: 8, seed: 12))
        let index = try #require(result.rooms.firstIndex { $0.number != nil && !$0.inventory.isEmpty })
        let number = try #require(result.rooms[index].number)
        let offline = result.rooms[index].inventory

        var written = MapRoomWriterResult(title: nil, summary: nil, rooms: [:], usedOnDevice: true, usedPrivateCloud: false)
        written.rooms[number] = MapRoomWriterResult.Room(name: "Vault", text: "A cold vault.", inventory: "Gold, a map")
        #expect(result.applying(written).rooms[index].inventory == "Gold, a map")

        written.rooms[number] = MapRoomWriterResult.Room(name: "Vault", text: "A cold vault.", inventory: "")
        result = result.applying(written)
        #expect(result.rooms[index].inventory == offline)
    }

    // MARK: - Stairs

    @Test("Stairs up have treads of rising height; stairs down are not raised, they start on the floor")
    func treadsHaveDifferentHeights() throws {
        var floor = MapGeneratorFloor()
        floor.addArea(id: UUID(), kind: .staircase, cells: [MapGeneratorCell(x: 0, y: 0), MapGeneratorCell(x: 1, y: 0), MapGeneratorCell(x: 2, y: 0)])
        floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: -1, y: 0)])
        floor.addDoor(from: MapGeneratorCell(x: 0, y: 0), side: .west, style: .door)
        let area = floor.areas[0]
        let up = MapGeneratorStairs.steps(
            of: area, stair: MapGeneratedStair(direction: .up, entry: .west), story: 0, offset: .zero, ceiling: 2.6, texture: .planks
        )
        #expect(up.count >= 2)
        #expect(Set(up.map(\.height)).count == up.count, "two steps are as high")
        let ordered = up.sorted { $0.center.x < $1.center.x }
        let heights = ordered.map(\.height)
        #expect(heights == heights.sorted())
        #expect(up.allSatisfy { $0.kind == .step && $0.height > 0 && $0.height < 2.6 })
        // The treads fill the stairs end to end without a gap.
        let total = ordered.reduce(Float(0)) { $0 + $1.width }
        #expect(abs(total - 3 * MapGeneratorBuilder.cellMeters) < 0.001)
        let down = MapGeneratorStairs.steps(
            of: area, stair: MapGeneratedStair(direction: .down, entry: .west), story: 0, offset: .zero, ceiling: 2.6, texture: .planks
        )
        #expect(down.isEmpty, "stairs down stand nowhere above the floor")
    }

    @Test("Stairs in an area wider than a square take one square, on the side of the door; the rest is floor")
    func stairsTakeALane() throws {
        let cells = (0..<3).flatMap { x in (0..<2).map { MapGeneratorCell(x: x, y: $0) } }
        for (doorY, lane, expectedY) in [(0, MapGeneratorStairLane.near, Float(0.75)), (1, .far, 2.25)] {
            var floor = MapGeneratorFloor()
            floor.addArea(id: UUID(), kind: .staircase, cells: cells)
            floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: -1, y: doorY)])
            floor.addDoor(from: MapGeneratorCell(x: 0, y: doorY), side: .west, style: .door)
            let stair = try #require(MapGeneratorStairs.stair(of: floor.areas[0], in: floor, exitStyle: nil))
            #expect(stair.lane == lane)
            let steps = MapGeneratorStairs.steps(
                of: floor.areas[0], stair: stair, story: 0, offset: .zero, ceiling: 2.6, texture: .planks
            )
            #expect(steps.allSatisfy { abs($0.depth - MapGeneratorBuilder.cellMeters) < 0.001 && abs($0.center.y - expectedY) < 0.001 })
        }
    }

    @Test("The way in decides which end of the stairs is entered")
    func entryIsWhereTheDoorIs() throws {
        for (side, cell, expected) in [
            (MapGeneratorSide.west, MapGeneratorCell(x: 0, y: 0), MapGeneratorSide.west),
            (.east, MapGeneratorCell(x: 2, y: 0), .east)
        ] {
            var floor = MapGeneratorFloor()
            floor.addArea(id: UUID(), kind: .staircase, cells: [MapGeneratorCell(x: 0, y: 0), MapGeneratorCell(x: 1, y: 0), MapGeneratorCell(x: 2, y: 0)])
            floor.addArea(id: UUID(), kind: .hall, cells: [cell.moved(side)])
            floor.addDoor(from: cell, side: side, style: .door)
            let stair = try #require(MapGeneratorStairs.stair(of: floor.areas[0], in: floor, exitStyle: nil))
            #expect(stair.entry == expected)
            #expect(stair.direction == .up)
        }
    }

    @Test("The kind and the link decide whether stairs lead up or down")
    func directionFollowsTheLink() throws {
        var floor = MapGeneratorFloor()
        floor.addArea(id: UUID(), kind: .stairsDown, cells: [MapGeneratorCell(x: 0, y: 0), MapGeneratorCell(x: 1, y: 0)])
        #expect(MapGeneratorStairs.stair(of: floor.areas[0], in: floor, exitStyle: nil)?.direction == .down)
        floor.addArea(id: UUID(), kind: .staircase, cells: [MapGeneratorCell(x: 0, y: 3), MapGeneratorCell(x: 1, y: 3)])
        #expect(MapGeneratorStairs.stair(of: floor.areas[1], in: floor, exitStyle: .stairsDown)?.direction == .down)
        #expect(MapGeneratorStairs.stair(of: floor.areas[1], in: floor, exitStyle: .stairsUp)?.direction == .up)
        floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: 5, y: 5)])
        #expect(MapGeneratorStairs.stair(of: floor.areas[2], in: floor, exitStyle: nil) == nil)
    }

    @Test("A generated building with two floors has stairs that lead up below and down above, with treads", arguments: [3, 4, 5, 6])
    func buildingStairs(_ seed: Int) throws {
        let result = MapGeneratorBuilder.generate(Self.settings(.building, .manor, rooms: 16, floors: 2, seed: UInt64(seed)))
        #expect(!result.picture.stairs.isEmpty)
        for (id, stair) in result.picture.stairs {
            let room = try #require(result.room(id))
            let exit = room.exits.first { $0.style == .stairsUp || $0.style == .stairsDown }
            if let exit { #expect(stair.direction == (exit.style == .stairsUp ? .up : .down)) }
            #expect(result.picture.stairIds.contains(id))
        }
        let treads = result.plan.furniture.filter { $0.kind == .step }
        #expect(treads.count >= result.picture.stairs.values.filter { $0.direction == .up }.count * 2)
        #expect(Set(treads.map(\.id)).count == treads.count, "two treads share an id")
        #expect(result.picture.stairs.values.contains { $0.direction == .up })
        #expect(result.picture.stairs.values.contains { $0.direction == .down })
    }

    @Test("A step is one slab as high as its entry")
    func stepIsOneSlab() {
        let kind = MapFurnitureKind.step
        #expect(kind.parts.count == 1)
        #expect(kind.parts[0].base == 0)
        #expect(kind.parts[0].top == kind.nominalSize.height)
    }

    @Test("The plan draws the arrow and the word of the stairs")
    @MainActor
    func planDrawsStairIndicators() throws {
        let result = MapGeneratorBuilder.generate(Self.settings(.building, .house, rooms: 14, floors: 2, seed: 8))
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        var without = result.picture
        without.stairs = [:]
        let withIndicators = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture))
        let bare = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: without))
        #expect(withIndicators != bare)
    }

    // MARK: - Sealed rooms

    @Test("A dungeon gets chambers that no door leads to", arguments: dungeons)
    func dungeonsGetSealedChambers(_ settings: MapGeneratorSettings) throws {
        let layout = MapGeneratorBuilder.layoutFloors(settings)
        for floor in layout.floors {
            let sealed = floor.areas.indices.filter { floor.areas[$0].kind == .sealedChamber }
            #expect(sealed.count <= MapGeneratorSealedRooms.maximumPerFloor)
            for index in sealed {
                // No door and no link at all, and not a single cell shared with another area.
                #expect(!floor.links.contains { [$0.first, $0.second, $0.passage].contains(index) })
                for cell in floor.areas[index].cells {
                    #expect(floor.owner[cell] == index)
                    for side in MapGeneratorSide.allCases {
                        #expect(floor.doors[MapGeneratorEdge(cell: cell, side: side)] == nil)
                    }
                }
            }
        }
    }

    @Test("Across the dungeon samples, there are sealed chambers")
    func sealedChambersExist() {
        let counts = Self.dungeons.map { settings in
            MapGeneratorBuilder.layoutFloors(settings).floors.flatMap(\.areas).count { $0.kind == .sealedChamber }
        }
        #expect(counts.contains { $0 > 0 })
    }

    @Test("A sealed chamber is a numbered room with a text, no exits and no way in", arguments: dungeons)
    func sealedChamberHasItsText(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        for room in result.rooms where room.kind == .sealedChamber {
            #expect(room.number != nil)
            #expect(room.exits.isEmpty)
            #expect(!result.rooms.contains { $0.exits.contains { $0.roomId == room.id } })
            #expect(result.entryContent(of: room).contains(String(localized: "No door leads here: only a broken wall, a tunnel or magic gets one in.", bundle: .module)))
        }
    }

    @Test("Switching the chambers off removes them and leaves the other rooms as they are", arguments: dungeons)
    func switchOffLeavesTheRestAlone(_ settings: MapGeneratorSettings) {
        var off = settings
        off.hasSealedRooms = false
        let with = MapGeneratorBuilder.layoutFloors(settings)
        let without = MapGeneratorBuilder.layoutFloors(off)
        #expect(without.floors.flatMap(\.areas).allSatisfy { $0.kind != .sealedChamber })
        #expect(with.floors.count == without.floors.count)
        for (first, second) in zip(with.floors, without.floors) {
            let kept = first.areas.filter { $0.kind != .sealedChamber }
            #expect(kept == second.areas)
            #expect(first.doors == second.doors)
        }
    }

    @Test("Building and cave places have no sealed chambers")
    func onlyDungeonsHaveThem() {
        for settings in Self.buildings + [Self.settings(.cave, .caverns, rooms: 12, seed: 4)] {
            #expect(MapGeneratorBuilder.layoutFloors(settings).floors.flatMap(\.areas).allSatisfy { $0.kind != .sealedChamber })
        }
    }

    @Test("A sealed chamber fits only in free ground that touches a room")
    func fitsRules() {
        var floor = MapGeneratorFloor()
        floor.addArea(id: UUID(), kind: .chamber, cells: MapGeneratorRect(x: 0, y: 0, width: 3, height: 3).cells)
        #expect(MapGeneratorSealedRooms.fits(MapGeneratorRect(x: 3, y: 0, width: 2, height: 2), in: floor))
        #expect(!MapGeneratorSealedRooms.fits(MapGeneratorRect(x: 2, y: 2, width: 2, height: 2), in: floor), "overlaps a room")
        #expect(!MapGeneratorSealedRooms.fits(MapGeneratorRect(x: 6, y: 6, width: 2, height: 2), in: floor), "touches no room")
    }

    // MARK: - Settings

    @Test("The sealed chamber is a kind with a name, a text and no way in from outside")
    func sealedKindProfile() {
        let profile = MapGeneratorKind.sealedChamber.profile
        #expect(!String(localized: profile.name).isEmpty)
        #expect(!String(localized: profile.blurb).isEmpty)
        #expect(MapGeneratorKind.sealedChamber.englishName == "sealed chamber")
    }
}
