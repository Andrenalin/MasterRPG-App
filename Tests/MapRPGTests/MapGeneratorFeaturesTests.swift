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

    @Test("Carpets, round carpets, runners and rugs are flat, the other kinds are not")
    func onlyCarpetsAreFlat() {
        #expect(MapFurnitureKind.allCases.filter(\.isFlat) == [.carpet, .roundCarpet, .runner, .furRug])
    }

    @Test("The variants of a kind keep the raw values after the step, so saved maps do not change")
    func variantsFollowTheStep() {
        #expect(MapFurnitureKind.step.rawValue == 22)
        #expect(MapFurnitureKind.strawSack.rawValue == 23)
    }

    @Test("The variants are made: beds, tables, chairs, cupboards, shelves, rugs, chests and barrels")
    func variantsAreMade() {
        var kinds = Set<MapFurnitureKind>()
        for settings in Self.buildings + Self.dungeons {
            kinds.formUnion(MapGeneratorBuilder.generate(settings).plan.furniture.map(\.kind))
        }
        let variants: [MapFurnitureKind] = [
            .strawSack, .doubleBed, .bunkBed, .canopyBed, .longTable, .desk, .stool, .armchair, .wardrobe, .dresser, .wallShelf,
            .weaponRack, .roundCarpet, .coffer, .largeChest, .crate, .keg
        ]
        let missing = variants.filter { !kinds.contains($0) }
        #expect(missing.count <= 3, "no \(missing) in any sample")
        #expect(kinds.filter { $0.isFlat && $0 != .carpet }.isEmpty == false)
    }

    @Test("Furniture of one kind is made of different materials, the same way for the same seed")
    func materialsVary() {
        var byKind: [MapFurnitureKind: Set<MapGeneratorFloorTexture>] = [:]
        for settings in Self.buildings + Self.dungeons {
            let furniture = MapGeneratorBuilder.generate(settings).plan.furniture
            #expect(furniture.map(\.texture) == MapGeneratorBuilder.generate(settings).plan.furniture.map(\.texture))
            for piece in furniture { byKind[piece.kind, default: []].insert(piece.texture) }
        }
        for kind in [MapFurnitureKind.bed, .table, .chest, .cupboard, .barrel] {
            #expect((byKind[kind]?.count ?? 0) >= 3, "\(kind) is made of \(byKind[kind] ?? [])")
        }
        #expect(byKind[.chest]?.contains(.ironPlate) == true, "some chests are iron-bound")
        #expect(byKind[.fireplace]?.count ?? 0 >= 2)
        #expect(byKind[.carpet] == [.carpet])
    }

    @Test("The pieces of a room mostly share their wood")
    func roomsShareTheirWood() {
        var shared = 0
        var total = 0
        for settings in Self.buildings {
            let result = MapGeneratorBuilder.generate(settings)
            for room in result.plan.rooms {
                let woods = result.plan.furniture
                    .filter { $0.story == room.story && RoomScanGeometry.contains(room.outline, point: $0.center) }
                    .filter { [MapFurnitureKind.bed, .table, .chair, .cupboard, .bookcase, .shelf].contains($0.kind) }
                    .map(\.texture)
                guard woods.count >= 3 else { continue }
                total += 1
                let counts = Dictionary(grouping: woods, by: { $0 }).mapValues(\.count)
                if (counts.values.max() ?? 0) * 2 > woods.count { shared += 1 }
            }
        }
        #expect(total > 0)
        #expect(shared * 10 >= total * 7, "\(shared) of \(total) rooms share a wood")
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
        for carpet in result.plan.furniture where carpet.kind.isFlat {
            #expect(carpet.height == Float(carpet.kind.nominalSize.height))
            let room = result.plan.rooms.first { $0.story == carpet.story && RoomScanGeometry.contains($0.outline, point: carpet.center) }
            #expect(room != nil)
            #expect(carpet.texture == .carpet)
        }
    }

    @Test("A room that has furniture has an inventory that names things the furniture can hold", arguments: buildings)
    func roomsHaveAnInventory(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        for room in result.rooms where !room.furniture.isEmpty {
            let holdsSomething = room.furniture.contains { !$0.isFlat && ![.chair, .stool, .armchair, .bench, .toilet, .step].contains($0) }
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
            of: area, stair: MapGeneratedStair(direction: .up, entry: .west), story: 0, offset: .zero, texture: .planks
        )
        #expect(up.count >= 2)
        #expect(Set(up.map(\.height)).count == up.count, "two steps are as high")
        let ordered = up.sorted { $0.center.x < $1.center.x }
        let heights = ordered.map(\.height)
        #expect(heights == heights.sorted())
        #expect(up.allSatisfy { $0.kind == .step && $0.height > 0 && $0.height < 2.6 })
        // Default steps: 19 cm risers and 27 cm treads, one riser fewer than treads' count plus one, the last leading to the floor above.
        #expect(up.count == 13)
        #expect(ordered.allSatisfy { abs($0.width - 0.27) < 0.001 })
        let rise = 2.6 / 14
        #expect(abs(Double(heights[0]) - rise) < 0.001)
        #expect(abs(Double(heights[12]) - rise * 13) < 0.001)
        // The treads follow each other without a gap, and the stairs end before the end of a long room.
        for (before, after) in zip(ordered, ordered.dropFirst()) {
            #expect(abs((before.center.x + before.width / 2) - (after.center.x - after.width / 2)) < 0.001)
        }
        let total = ordered.reduce(Float(0)) { $0 + $1.width }
        #expect(total < 3 * MapGeneratorBuilder.cellMeters)
        let down = MapGeneratorStairs.steps(
            of: area, stair: MapGeneratedStair(direction: .down, entry: .west), story: 0, offset: .zero, texture: .planks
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
                of: floor.areas[0], stair: stair, story: 0, offset: .zero, texture: .planks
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
        // A ladder is one piece, every other stair has at least two treads.
        let treads = result.plan.furniture.filter { $0.kind == .step || $0.kind == .ladder }
        #expect(treads.count >= result.picture.stairs.values.filter { $0.direction == .up }.count)
        #expect(Set(treads.map(\.id)).count == treads.count, "two treads share an id")
        #expect(result.picture.stairs.values.contains { $0.direction == .up })
        #expect(result.picture.stairs.values.contains { $0.direction == .down })
    }

    // MARK: - Stair styles

    /// The stair area of `across` squares by `along` squares, entered from the west, with the door on the north side.
    private static func stairArea(across: Int, along: Int) -> (floor: MapGeneratorFloor, area: MapGeneratorArea) {
        var floor = MapGeneratorFloor()
        let cells = (0..<along).flatMap { x in (0..<across).map { MapGeneratorCell(x: x, y: $0) } }
        floor.addArea(id: UUID(), kind: .staircase, cells: cells)
        floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: -1, y: 0)])
        floor.addDoor(from: MapGeneratorCell(x: 0, y: 0), side: .west, style: .door)
        return (floor, floor.areas[0])
    }

    private static func layout(of style: MapGeneratorStairStyle, across: Int, along: Int, entry: MapGeneratorSide = .west) -> MapGeneratorStairLayout {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        var stair = MapGeneratedStair(direction: .up, entry: entry, lane: across > 1 ? .near : .whole, style: style)
        if style == .wide { stair.lane = .whole }
        let isAlongX = entry == .east || entry == .west
        let box = CGRect(
            x: 0, y: 0, width: CGFloat(isAlongX ? along : across) * cell, height: CGFloat(isAlongX ? across : along) * cell
        )
        return stair.layout(in: box, cell: cell)
    }

    /// The corners of a tread after its turn.
    private static func corners(of tread: MapGeneratorStairTread) -> [CGPoint] {
        MapFurnitureShape.footprint(center: tread.center, width: tread.width, depth: tread.depth, angle: tread.angle)
    }

    @Test("Every stair style stays inside its area, in every direction", arguments: MapGeneratorStairStyle.allCases, [MapGeneratorSide.west, .east, .north, .south])
    func stylesStayInsideTheArea(_ style: MapGeneratorStairStyle, _ entry: MapGeneratorSide) {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        let isAlongX = entry == .east || entry == .west
        let across = 2
        let along = 3
        let box = CGRect(
            x: 0, y: 0, width: CGFloat(isAlongX ? along : across) * cell, height: CGFloat(isAlongX ? across : along) * cell
        )
        let layout = Self.layout(of: style, across: across, along: along, entry: entry)
        for tread in layout.treads {
            for corner in Self.corners(of: tread) {
                #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(corner), "\(style) \(entry): a tread leaves the area")
            }
        }
        if let ladder = layout.ladder {
            for corner in MapFurnitureShape.footprint(center: ladder.center, width: ladder.width, depth: ladder.depth, angle: ladder.angle) {
                #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(corner), "\(style) \(entry): the ladder leaves the area")
            }
        }
        for point in layout.guide {
            #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(point), "\(style) \(entry): the arrow leaves the area")
        }
    }

    @Test("A narrow stair is narrower than a straight one, a wide stair fills the area across")
    func narrowAndWideStairs() {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        let straight = Self.layout(of: .straight, across: 2, along: 3)
        let narrow = Self.layout(of: .narrow, across: 2, along: 3)
        let wide = Self.layout(of: .wide, across: 2, along: 3)
        #expect(straight.treads.allSatisfy { abs($0.depth - cell) < 0.001 })
        #expect(narrow.treads.allSatisfy { $0.depth < cell * 0.7 && $0.depth > 0.5 })
        #expect(wide.treads.allSatisfy { abs($0.depth - 2 * cell) < 0.001 })
        // A steep stair has fewer, higher and shallower steps: it is shorter than a straight one for the same climb.
        #expect(narrow.treads.count < straight.treads.count)
        #expect(narrow.treads[0].width < straight.treads[0].width)
        #expect(narrow.riserCount < straight.riserCount)
        // A wide stair in a one-square area is a straight one.
        #expect(Self.layout(of: .wide, across: 1, along: 3).treads == Self.layout(of: .straight, across: 1, along: 3).treads)
    }

    @Test("An L has two flights and a landing: its steps rise one by one and the second flight turns")
    func lShapedStair() throws {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        let layout = Self.layout(of: .lShaped, across: 2, along: 4)
        #expect(layout.treads.map(\.level) == Array(1...layout.treads.count))
        // The first flight runs along x, the second across the area: the last tread lies next to the landing, not behind it.
        let landing = try #require(layout.treads.first { abs($0.width - cell) < 0.001 && abs($0.depth - cell) < 0.001 })
        let last = try #require(layout.treads.last)
        #expect(landing.level < last.level)
        #expect(abs(last.center.x - landing.center.x) < 0.001, "the second flight leaves the landing sideways")
        #expect(last.center.y > landing.center.y)
        #expect(layout.guide.count == 3)
        // An area too small for two flights gets a straight stair.
        #expect(Self.layout(of: .lShaped, across: 1, along: 4).treads == Self.layout(of: .straight, across: 1, along: 4).treads)
        #expect(Self.layout(of: .lShaped, across: 2, along: 2).treads == Self.layout(of: .straight, across: 2, along: 2).treads)
    }

    @Test("A spiral has a wedge for every step that turn all the way round and rise one by one")
    func spiralStair() {
        let layout = Self.layout(of: .spiral, across: 1, along: 3)
        #expect(layout.treads.count == 13)
        #expect(layout.treads.map(\.level) == Array(1...13))
        // The first one points back at the entry (west), the next ones turn on.
        #expect(abs(abs(layout.treads[0].angle) - .pi) < 0.001)
        #expect(Set(layout.treads.map { ($0.angle * 100).rounded() }).count == 13)
        // The spiral stands in the corner at the far wall; the rest of a long area is floor in front of it.
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        #expect(abs(layout.span.upperBound - 3 * cell) < 0.001)
        #expect(layout.span.lowerBound > 0)
    }

    @Test("The steps follow the height: a higher wall gets more steps of the same size, never a stretched stair")
    func stepsFollowTheHeight() {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        let box = CGRect(x: 0, y: 0, width: 6 * cell, height: cell)
        func layout(height: Double) -> MapGeneratorStairLayout {
            MapGeneratedStair(direction: .up, entry: .west, height: height).layout(in: box, cell: cell)
        }
        let low = layout(height: 2.2)
        let high = layout(height: 3.2)
        #expect(low.riserCount == 12)
        #expect(high.riserCount == 17)
        #expect(low.treads.allSatisfy { abs($0.width - 0.27) < 0.001 })
        #expect(high.treads.allSatisfy { abs($0.width - 0.27) < 0.001 })
        // The highest end is at the far wall; the stairs of a long room stop short of its entry end, where the floor is.
        #expect(abs(low.span.upperBound - box.width) < 0.001)
        #expect(abs((low.span.upperBound - low.span.lowerBound) - 11 * 0.27) < 0.001)
        #expect(high.span.lowerBound < low.span.lowerBound)
        #expect(high.span.lowerBound > 0, "the stairs of a long room stop short of its entry end")
    }

    @Test("Stairs that do not fit the length of the area are squeezed, steeper, and in the end a ladder, never a spiral")
    func stairsThatDoNotFit() {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        func built(height: Double, along: CGFloat) -> MapGeneratorStairStyle {
            MapGeneratedStair(direction: .up, entry: .west, height: height).builtStyle(across: cell, along: along, cell: cell)
        }
        #expect(built(height: 2.6, along: 3 * cell) == .straight, "squeezed, not stretched")
        #expect(built(height: 2.6, along: 2 * cell) == .straight)
        #expect(built(height: 4.5, along: 2 * cell) == .ladder, "a spiral is only built where the planner chose one for the whole stack")
        let squeezed = MapGeneratedStair(direction: .up, entry: .west, height: 2.6).layout(in: CGRect(x: 0, y: 0, width: 2 * cell, height: cell), cell: cell)
        #expect(squeezed.span.upperBound <= 2 * cell + 0.001)
        #expect(squeezed.treads.allSatisfy { $0.width >= 0.22 })
    }

    @Test("The stairs lie along a wall without doors; a door at the start or the end of the stairs is fine")
    func stairsAvoidWallsWithDoors() throws {
        // Three squares long, two wide. A door in the long south wall next to the start, and one at the west end.
        for doorSide in [MapGeneratorSide.north, .south] {
            var floor = MapGeneratorFloor()
            let cells = (0..<3).flatMap { x in (0..<2).map { MapGeneratorCell(x: x, y: $0) } }
            floor.addArea(id: UUID(), kind: .staircase, cells: cells)
            let doorY = doorSide == .north ? 0 : 1
            floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: -1, y: doorY)])
            floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: 1, y: doorY + (doorSide == .north ? -1 : 1))])
            floor.addDoor(from: MapGeneratorCell(x: 0, y: doorY), side: .west, style: .door)
            floor.addDoor(from: MapGeneratorCell(x: 1, y: doorY), side: doorSide, style: .door)
            let stair = try #require(MapGeneratorStairs.stair(of: floor.areas[0], in: floor, exitStyle: nil))
            #expect(stair.entry == .west)
            #expect(stair.lane == (doorSide == .north ? .far : .near), "\(doorSide): the stairs lie along the wall with the door")
            #expect(MapGeneratorStairs.doorsInTheWay(of: stair, in: floor.areas[0], floor: floor) == 0)
        }
    }

    @Test("A door in the long wall in front of the stairs, where the floor is, does not matter")
    func doorBeyondTheStairsIsFine() throws {
        // Six squares long: the stairs (about 3.5 m) end at a wall and leave the squares in front of them as floor. The door in the
        // long wall is in the last square, so the stairs run to the west wall, which has a door of its own.
        var floor = MapGeneratorFloor()
        floor.addArea(id: UUID(), kind: .staircase, cells: (0..<6).map { MapGeneratorCell(x: $0, y: 0) })
        floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: -1, y: 0)])
        floor.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: 5, y: -1)])
        floor.addDoor(from: MapGeneratorCell(x: 0, y: 0), side: .west, style: .door)
        floor.addDoor(from: MapGeneratorCell(x: 5, y: 0), side: .north, style: .door)
        let stair = try #require(MapGeneratorStairs.stair(of: floor.areas[0], in: floor, exitStyle: nil))
        #expect(stair.entry == .east, "one steps onto the stairs from the east, and the highest end is at the west wall")
        #expect(MapGeneratorStairs.doorsInTheWay(of: stair, in: floor.areas[0], floor: floor) == 0)
    }

    @Test("A ladder is one thin piece with its back at the far wall and no treads")
    func ladderStair() throws {
        let cell = CGFloat(MapGeneratorBuilder.cellMeters)
        for (entry, wall) in [(MapGeneratorSide.west, CGPoint(x: 3 * cell, y: cell / 2)), (.east, CGPoint(x: 0, y: cell / 2))] {
            let layout = Self.layout(of: .ladder, across: 1, along: 3, entry: entry)
            #expect(layout.treads.isEmpty)
            let ladder = try #require(layout.ladder)
            #expect(abs(ladder.center.x - wall.x) < ladder.depth, "\(entry): the ladder is not at the far wall")
            #expect(abs(ladder.center.y - wall.y) < 0.001)
            // The piece's back (negative y after the turn) is toward the wall.
            let back = CGPoint(x: ladder.center.x + sin(ladder.angle) * ladder.depth, y: ladder.center.y - cos(ladder.angle) * ladder.depth)
            #expect(abs(back.x - wall.x) < abs(ladder.center.x - wall.x))
        }
    }

    @Test("The steps of every style rise, have their own ids and are made of treads or a ladder", arguments: MapGeneratorStairStyle.allCases)
    func stepsOfEveryStyle(_ style: MapGeneratorStairStyle) throws {
        let (floor, area) = Self.stairArea(across: 2, along: 4)
        var stair = try #require(MapGeneratorStairs.stair(of: area, in: floor, exitStyle: nil))
        stair.style = style
        if style == .wide { stair.lane = .whole }
        let up = MapGeneratorStairs.steps(of: area, stair: stair, story: 0, offset: .zero, texture: .planks)
        #expect(Set(up.map(\.id)).count == up.count)
        if style == .ladder {
            #expect(up.map(\.kind) == [.ladder])
            #expect(up[0].height > 1.8 && up[0].height < 2.6)
        } else {
            #expect(up.allSatisfy { $0.kind == .step && $0.height > 0 && $0.height < 2.6 })
            let heights = up.map(\.height)
            #expect(Set(heights).count == heights.count, "two steps are as high")
            #expect(heights == heights.sorted())
        }
        stair.direction = .down
        #expect(MapGeneratorStairs.steps(of: area, stair: stair, story: 0, offset: .zero, texture: .planks).isEmpty)
    }

    @Test("The style that is chosen fits the area and the place")
    func styleFitsTheAreaAndThePlace() throws {
        var narrowSeen = Set<MapGeneratorStairStyle>()
        var wideSeen = Set<MapGeneratorStairStyle>()
        var manorSeen = Set<MapGeneratorStairStyle>()
        var hideoutSeen = Set<MapGeneratorStairStyle>()
        for seed in UInt64(1)...200 {
            var random = MapGeneratorRandom(seed: seed)
            let slim = Self.stairArea(across: 1, along: 3)
            let slimStair = try #require(MapGeneratorStairs.stair(of: slim.area, in: slim.floor, exitStyle: nil))
            narrowSeen.insert(MapGeneratorStairs.style(of: slim.area, stair: slimStair, in: slim.floor, settings: Self.settings(.building, .house, rooms: 8, seed: seed), random: &random))
            let broad = Self.stairArea(across: 2, along: 4)
            let broadStair = try #require(MapGeneratorStairs.stair(of: broad.area, in: broad.floor, exitStyle: nil))
            wideSeen.insert(MapGeneratorStairs.style(of: broad.area, stair: broadStair, in: broad.floor, settings: Self.settings(.dungeon, .fortress, rooms: 8, seed: seed), random: &random))
            manorSeen.insert(MapGeneratorStairs.style(of: broad.area, stair: broadStair, in: broad.floor, settings: Self.settings(.building, .manor, rooms: 8, seed: seed), random: &random))
            hideoutSeen.insert(MapGeneratorStairs.style(of: broad.area, stair: broadStair, in: broad.floor, settings: Self.settings(.building, .hideout, rooms: 8, seed: seed), random: &random))
        }
        #expect(!narrowSeen.contains(.wide) && !narrowSeen.contains(.lShaped), "a one-square area holds no wide or L-shaped stair")
        #expect(narrowSeen.contains(.straight) && narrowSeen.contains(.narrow) && narrowSeen.contains(.ladder))
        #expect(wideSeen.isSuperset(of: [.straight, .wide, .lShaped, .spiral]))
        #expect(!manorSeen.contains(.ladder), "a manor has no ladder")
        #expect(hideoutSeen.contains(.ladder) && !hideoutSeen.contains(.spiral))
    }

    @Test("Generated places have stairs of several styles, and the picture draws every one of them")
    @MainActor
    func generatedPlacesHaveDifferentStairs() throws {
        var styles = Set<MapGeneratorStairStyle>()
        for settings in Self.buildings + Self.dungeons {
            var floors = settings
            floors.floors = 2
            let result = MapGeneratorBuilder.generate(floors)
            styles.formUnion(result.picture.stairs.values.map(\.style))
            for stair in result.picture.stairs.values where stair.style == .ladder && stair.direction == .up {
                #expect(result.plan.furniture.contains { $0.kind == .ladder }, "a ladder up has its piece")
            }
            let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
            #expect(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture) != nil)
        }
        #expect(styles.count >= 4, "only \(styles) in all samples")
    }

    @Test("A staircase of another style looks different on the plan")
    @MainActor
    func stylesLookDifferent() throws {
        var pictures: [Data] = []
        let result = MapGeneratorBuilder.generate(Self.settings(.building, .manor, rooms: 14, floors: 2, seed: 8))
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        for style in [MapGeneratorStairStyle.straight, .spiral] {
            var picture = result.picture
            picture.stairs = picture.stairs.mapValues { stair in
                var changed = stair
                changed.style = style
                return changed
            }
            pictures.append(try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: picture)))
        }
        #expect(pictures[0] != pictures[1])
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
