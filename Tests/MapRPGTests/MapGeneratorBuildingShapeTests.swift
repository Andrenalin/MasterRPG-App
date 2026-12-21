// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing
import simd

@testable import MapRPG

/// Buildings that are no rectangles: wings, side buildings, towers (square and round), floors that differ from part to part, and
/// a cellar that is dug like a dungeon.
@Suite("Map generator building shapes")
struct MapGeneratorBuildingShapeTests {
    private static func settings(
        _ purpose: MapGeneratorPurpose, shape: MapGeneratorBuildingShape = .automatic, rooms: Int, floors: Int = 1,
        cellar: Bool = false, towers: Bool = true, seed: UInt64
    ) -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = purpose
        settings.buildingShape = shape
        settings.roomCount = rooms
        settings.floors = floors
        settings.hasCellar = cellar
        settings.hasTowers = towers
        settings.seed = seed
        return settings
    }

    /// Every shape, a few purposes, sizes and floors.
    private static var matrix: [MapGeneratorSettings] {
        var result: [MapGeneratorSettings] = []
        var seed: UInt64 = 5000
        for shape in MapGeneratorBuildingShape.allCases {
            for purpose in [MapGeneratorPurpose.manor, .fortress, .tavern, .temple, .house] {
                for rooms in [4, 9, 16, 30, 40] {
                    for floors in [1, 3] {
                        seed += 1
                        result.append(settings(purpose, shape: shape, rooms: rooms, floors: floors, cellar: seed % 2 == 0, seed: seed))
                    }
                }
            }
        }
        return result
    }

    @Test("Every shape has the rooms asked, each floor is one piece, and every room can be reached", arguments: matrix)
    func keepsTheRules(_ settings: MapGeneratorSettings) {
        let asked = settings.normalized()
        let layout = MapGeneratorBuilder.layoutFloors(settings)
        let name = "\(asked.buildingShape) \(asked.purpose) rooms \(asked.roomCount) floors \(asked.floors) cellar \(asked.hasCellar) seed \(asked.seed)"

        for (index, floor) in layout.floors.enumerated() {
            // Towers above the roof of the building stand apart: each is a piece of its own, reached by its own stairs.
            let story = layout.program.stories[index]
            let pieces = story.wings.contains { $0.wing == 0 } ? 1 : max(story.wings.count, 1)
            #expect(floor.areas.reduce(0) { $0 + $1.cells.count } == floor.owner.count, "overlap: \(name)")
            for area in floor.areas where !area.cells.isEmpty {
                #expect(MapGeneratorTowerLayout.isConnected(area.cells), "a room in pieces: \(name)")
            }
            for link in floor.links {
                for edge in link.edges {
                    let owners = [floor.owner[edge.cells.first], floor.owner[edge.cells.second]]
                    #expect(owners[0] != owners[1], "a door inside one area: \(name)")
                }
            }
            // One piece through the doors.
            var starts = 0
            var before: Set<Int> = []
            for area in MapGeneratorBuilder.areaNumberingOrder(of: floor) {
                let joined = floor.links.contains { link in
                    let ends = [link.first, link.second] + (link.passage.map { [$0] } ?? [])
                    return ends.contains(area) && ends.contains { before.contains($0) && $0 != area }
                }
                if !joined { starts += 1 }
                before.insert(area)
            }
            #expect(starts <= pieces, "\(starts) pieces: \(name)")
        }

        let result = MapGeneratorBuilder.generate(settings)
        let counted = result.rooms.count { room in
            guard let kind = room.kind else { return false }
            return !kind.profile.isCirculation
        }
        #expect(counted == asked.roomCount, "\(counted) rooms: \(name)")
        #expect(result.rooms.compactMap(\.entrance).count == 1, "ways in: \(name)")

        guard let first = result.rooms.first(where: { $0.number == 1 }) else {
            Issue.record("no first room: \(name)")
            return
        }
        var neighbours: [UUID: Set<UUID>] = [:]
        for room in result.rooms {
            for exit in room.exits {
                neighbours[room.id, default: []].insert(exit.roomId)
                neighbours[exit.roomId, default: []].insert(room.id)
            }
        }
        var reached: Set<UUID> = [first.id]
        var queue = [first.id]
        while let id = queue.popLast() {
            for next in neighbours[id] ?? [] where reached.insert(next).inserted { queue.append(next) }
        }
        let lost = result.rooms.filter { $0.number != nil && !reached.contains($0.id) }
        #expect(lost.isEmpty, "not reached \(lost.map(\.title)): \(name)")
    }

    @Test("The same answers and seed give the same building")
    func isDeterministic() {
        let answers = Self.settings(.fortress, shape: .courtyard, rooms: 24, floors: 3, cellar: true, seed: 77)
        #expect(MapGeneratorBuilder.generate(answers) == MapGeneratorBuilder.generate(answers))
    }

    // MARK: - Shapes

    /// Whether the floor is a block: its squares fill the smallest rectangle around them.
    private static func isRectangle(_ floor: MapGeneratorFloor) -> Bool {
        // The terrace in front of the way in lies outside the building.
        let cells = floor.areas.filter { $0.kind != .terrace }.flatMap(\.cells)
        guard let minX = cells.map(\.x).min(), let maxX = cells.map(\.x).max(),
              let minY = cells.map(\.y).min(), let maxY = cells.map(\.y).max() else { return true }
        return (maxX - minX + 1) * (maxY - minY + 1) == cells.count
    }

    @Test("A rectangle is a block; every other shape leaves out a corner or a yard", arguments: [
        MapGeneratorBuildingShape.lShape, .tShape, .uShape, .courtyard, .sideBuildings
    ])
    func shapesAreNoBlocks(_ shape: MapGeneratorBuildingShape) {
        var notBlocks = 0
        for seed in UInt64(1)...12 {
            let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.manor, shape: shape, rooms: 22, towers: false, seed: seed * 31))
            if !Self.isRectangle(layout.floors[0]) { notBlocks += 1 }
            // The way in stays on the outside.
            #expect(layout.floors[0].entrance != nil)
        }
        #expect(notBlocks >= 10, "\(shape): only \(notBlocks) of 12 are no blocks")

        let block = MapGeneratorBuilder.layoutFloors(Self.settings(.manor, shape: .rectangle, rooms: 22, towers: false, seed: 3))
        #expect(Self.isRectangle(block.floors[0]))
    }

    @Test("The automatic shape varies with the seed and the place")
    func automaticShapeVaries() {
        var shapes = Set<Int>()
        for seed in UInt64(1)...40 {
            let answers = Self.settings(.manor, rooms: 18, towers: false, seed: seed)
            let wings = MapGeneratorBuilder.layoutFloors(answers).program.wings
            shapes.insert(wings.count)
        }
        #expect(shapes.count >= 3, "always the same number of parts")

        // A small house stays one block.
        let small = MapGeneratorBuilder.layoutFloors(Self.settings(.house, rooms: 4, seed: 9))
        #expect(small.program.wings.filter { $0.role == .side }.isEmpty)
    }

    @Test("Wings and side buildings have fewer floors than the main building")
    func sideBuildingsAreLower() {
        var lower = 0
        for seed in UInt64(1)...12 {
            let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.manor, shape: .uShape, rooms: 30, floors: 3, towers: false, seed: seed * 7))
            let wings = layout.program.wings
            let main = wings[0]
            #expect(main.levels == 3)
            #expect(wings.allSatisfy { $0.levels <= main.levels })
            if wings.contains(where: { $0.role == .side && $0.levels < main.levels }) { lower += 1 }
            // The top floor has less ground than the ground floor.
            let cells = layout.floors.map(\.owner.count)
            if let ground = layout.program.stories.firstIndex(where: { $0.story == 0 }),
               let top = layout.program.stories.firstIndex(where: { $0.story == 2 }),
               wings.contains(where: { $0.role == .side && $0.levels < 3 }) {
                #expect(cells[top] < cells[ground])
            }
        }
        #expect(lower >= 8, "only \(lower) of 12 have a lower wing")
    }

    @Test("A building can have four floors above the ground; a dungeon has three levels")
    func allowsFourFloors() {
        var settings = Self.settings(.manor, rooms: 40, floors: 4, seed: 12)
        #expect(settings.maximumFloors == 4)
        let result = MapGeneratorBuilder.generate(settings)
        #expect(result.stories == [0, 1, 2, 3])
        #expect(result.picture.storyLabels[3] != nil)

        settings.structure = .dungeon
        settings.purpose = .crypt
        #expect(settings.maximumFloors == 3)
        settings.roomCount = 4
        #expect(settings.maximumFloors == 1)
        #expect(Self.settings(.manor, rooms: 5, seed: 1).maximumFloors == 1)
    }

    // MARK: - Towers

    @Test("A fortress has towers, a tower's top floor is one room, and a small tower holds one room per floor")
    func towersHoldFewRooms() {
        var withTowers = 0
        for seed in UInt64(1)...20 {
            let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.fortress, rooms: 24, floors: 3, seed: seed * 13))
            let towers = layout.program.wings.filter(\.isTower)
            if !towers.isEmpty { withTowers += 1 }
            for tower in towers {
                #expect(tower.levels >= 1 && tower.levels <= 3)
                for story in layout.program.stories {
                    guard let part = story.wings.first(where: { $0.wing == tower.id }) else { continue }
                    let rooms = part.rooms.count { !$0.profile.isCirculation }
                    #expect(rooms >= 1)
                    #expect(rooms <= tower.capacity(ofLevel: story.story), "tower of \(tower.size) squares has \(rooms) rooms on floor \(story.story)")
                    if tower.size < 6 { #expect(rooms == 1) }
                    if tower.levels > 1, story.story == tower.levels - 1 { #expect(rooms == 1, "the top floor of a tower is one room") }
                }
            }
        }
        #expect(withTowers >= 12, "only \(withTowers) of 20 fortresses have a tower")
    }

    @Test("Towers can be switched off")
    func towersCanBeOff() {
        for seed in UInt64(1)...15 {
            let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.fortress, rooms: 24, floors: 3, towers: false, seed: seed))
            #expect(layout.program.wings.allSatisfy { !$0.isTower })
        }
    }

    @Test("A tower is taller than the main building now and then, and then stands alone on its top floor")
    func towersRiseAboveTheBuilding() {
        var taller = 0
        for seed in UInt64(1)...30 {
            let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.fortress, rooms: 24, floors: 3, seed: seed * 5))
            let wings = layout.program.wings
            guard wings.contains(where: { $0.isTower && $0.levels > wings[0].levels }) else { continue }
            taller += 1
            guard let top = layout.program.stories.firstIndex(where: { $0.story == wings.map(\.levels).max()! - 1 }) else { continue }
            let areas = layout.floors[top].areas.filter { $0.kind?.profile.isCirculation == false }
            #expect(!areas.isEmpty)
            // On the floor above the main building only the tower is left: one piece, no wing.
            #expect(layout.program.stories[top].wings.allSatisfy { wings[$0.wing].isTower })
        }
        #expect(taller >= 3, "only \(taller) buildings have a tower above the roof")
    }

    @Test("Round towers have corners cut off, and their wall runs along a diagonal")
    func roundTowersAreCut() {
        var cut = 0
        var diagonals = 0
        for seed in UInt64(1)...40 {
            let answers = Self.settings(.fortress, rooms: 20, floors: 2, seed: seed * 3)
            let layout = MapGeneratorBuilder.layoutFloors(answers)
            guard layout.program.wings.contains(where: { $0.isTower && $0.isRound }) else { continue }
            if layout.floors.contains(where: { !$0.chamfers.isEmpty }) { cut += 1 }
            let result = MapGeneratorBuilder.generate(answers)
            let slanted = result.plan.surfaces.filter { surface in
                guard surface.kind == .wall else { return false }
                let delta = surface.end - surface.start
                return abs(delta.x) > 0.1 && abs(delta.y) > 0.1
            }
            if !slanted.isEmpty { diagonals += 1 }
            // A cut corner is not part of the room: no square of it is left out of an area by mistake, rooms stay pieces.
            for floor in layout.floors {
                for area in floor.areas where !area.cells.isEmpty {
                    #expect(MapGeneratorTowerLayout.isConnected(area.cells))
                }
                for chamfer in floor.chamfers {
                    #expect(chamfer.removedCells.allSatisfy { floor.owner[$0] == nil })
                    #expect(chamfer.behindCells.contains { floor.owner[$0] != nil })
                }
            }
        }
        #expect(cut >= 5, "only \(cut) round towers were cut")
        #expect(diagonals >= cut / 2, "the walls of cut towers are not diagonal")
    }

    @Test("A cut corner replaces the steps of the outline and of the walls")
    func chamferGeometry() {
        // A tower of 4 × 4 squares, the top left corner cut by one square.
        let rect = MapGeneratorRect(x: 0, y: 0, width: 4, height: 4)
        var floor = MapGeneratorFloor()
        floor.addArea(id: UUID(), kind: .study, cells: rect.cells)
        let chamfer = MapGeneratorChamfer(corner: MapGeneratorCorner(x: 0, y: 0), dx: 1, dy: 1, length: 1)
        let didCut = floor.cut(chamfer)
        #expect(didCut)
        #expect(floor.owner.count == 15)
        #expect(floor.owner[MapGeneratorCell(x: 0, y: 0)] == nil)
        // The outline goes from (1,0) to (0,1) in one line, with no step at (1,1).
        let outline = floor.outlineCorners(of: floor.areas[0].cells)
        #expect(outline.count == 5)
        #expect(!outline.contains(MapGeneratorCorner(x: 1, y: 1)))
        #expect(outline.contains(MapGeneratorCorner(x: 1, y: 0)) && outline.contains(MapGeneratorCorner(x: 0, y: 1)))
        // The two edges of the step are covered; the straight walls are not.
        #expect(floor.isCutStep(MapGeneratorEdge(cell: MapGeneratorCell(x: 1, y: 0), side: .west)))
        #expect(floor.isCutStep(MapGeneratorEdge(cell: MapGeneratorCell(x: 0, y: 1), side: .north)))
        #expect(!floor.isCutStep(MapGeneratorEdge(cell: MapGeneratorCell(x: 1, y: 0), side: .north)))
        #expect(!floor.isCutStep(MapGeneratorEdge(cell: MapGeneratorCell(x: 0, y: 1), side: .west)))

        // A corner next to another room cannot be cut.
        var crowded = MapGeneratorFloor()
        crowded.addArea(id: UUID(), kind: .study, cells: rect.cells)
        crowded.addArea(id: UUID(), kind: .hall, cells: [MapGeneratorCell(x: 0, y: -1)])
        let crowdedCut = crowded.cut(chamfer)
        #expect(!crowdedCut)
        #expect(crowded.chamfers.isEmpty)

        // A bigger cut takes a triangle of squares and still leaves one piece.
        var large = MapGeneratorFloor()
        large.addArea(id: UUID(), kind: .study, cells: MapGeneratorRect(x: 0, y: 0, width: 8, height: 8).cells)
        let largeCut = large.cut(MapGeneratorChamfer(corner: MapGeneratorCorner(x: 8, y: 8), dx: -1, dy: -1, length: 3))
        #expect(largeCut)
        #expect(large.owner.count == 64 - 6)
        let loop = large.outlineCorners(of: large.areas[0].cells)
        #expect(loop.contains(MapGeneratorCorner(x: 5, y: 8)) && loop.contains(MapGeneratorCorner(x: 8, y: 5)))
        #expect(!loop.contains(MapGeneratorCorner(x: 7, y: 7)))
    }

    @Test("A floor mirrored on its diagonal keeps its rooms, doors and sides")
    func transposing() {
        let layout = MapGeneratorBuilder.layoutFloors(Self.settings(.tavern, shape: .rectangle, rooms: 10, seed: 4))
        let floor = layout.floors[0]
        let turned = floor.transposed()
        #expect(turned.owner.count == floor.owner.count)
        #expect(turned.doors.count == floor.doors.count)
        #expect(turned.links.count == floor.links.count)
        #expect(turned.transposed() == floor)
        for link in turned.links {
            for edge in link.edges {
                let owners = [turned.owner[edge.cells.first], turned.owner[edge.cells.second]]
                #expect(owners[0] != owners[1])
            }
        }
    }

    @Test("A floor is split into the rooms asked, each one piece", arguments: [2, 3, 4])
    func partitions(_ count: Int) {
        let square = Set(MapGeneratorRect(x: 0, y: 0, width: 8, height: 8).cells)
        let corner = Set(MapGeneratorRect(x: 0, y: 0, width: 2, height: 2).cells)
        for cells in [square, square.subtracting(corner), Set(MapGeneratorRect(x: 0, y: 0, width: 6, height: 6).cells).subtracting(corner)] {
            let parts = MapGeneratorTowerLayout.partition(cells, into: count)
            #expect(parts.count == count)
            #expect(parts.reduce(0) { $0 + $1.count } == cells.count)
            #expect(Set(parts.flatMap { $0 }) == cells)
            for part in parts { #expect(MapGeneratorTowerLayout.isConnected(part)) }
        }
    }

    // MARK: - Floors

    @Test("Floors of a part keep their length; the stairs of every part lead up to the stairs of the same part")
    func stairsFollowTheParts() {
        for seed in UInt64(1)...15 {
            let answers = Self.settings(.manor, shape: .uShape, rooms: 30, floors: 3, cellar: true, seed: seed * 17)
            let layout = MapGeneratorBuilder.layoutFloors(answers)
            let program = layout.program
            // Every staircase belongs to a part, and the parts with several floors have one on every floor.
            for wing in program.wings {
                let stairs = program.stories.flatMap { story in
                    story.wings.filter { $0.wing == wing.id }.flatMap(\.rooms).filter { program.stairStacks[$0.id] == wing.id }
                }
                if wing.levels > 1 { #expect(stairs.count == wing.levels, "part \(wing.id) has \(stairs.count) staircases for \(wing.levels) floors") }
            }
            let result = MapGeneratorBuilder.generate(answers)
            let up = result.rooms.flatMap(\.exits).count { $0.style == .stairsUp }
            let down = result.rooms.flatMap(\.exits).count { $0.style == .stairsDown }
            #expect(up == down && up > 0)
        }
    }

    // MARK: - Cellar

    @Test("Most cellars are rooms next to each other without a hall; one in five has a dug part with passages")
    func cellarIsMostlyVaults() {
        var withPassages = 0
        var halls = 0
        let seeds = 60
        for seed in UInt64(1)...UInt64(seeds) {
            let answers = Self.settings(.house, shape: .rectangle, rooms: 16, floors: 1, cellar: true, towers: false, seed: seed * 19)
            let layout = MapGeneratorBuilder.layoutFloors(answers)
            guard let index = layout.program.stories.firstIndex(where: { $0.story == -1 }) else {
                Issue.record("no cellar")
                continue
            }
            let cellar = layout.floors[index]
            #expect(cellar.entrance == nil)
            #expect(cellar.areas.contains { $0.kind == .stairsUp })
            if cellar.areas.contains(where: { $0.isPassage }) { withPassages += 1 }
            if cellar.areas.contains(where: { $0.kind == .hall }) { halls += 1 }
        }
        // A house has no hall in its cellar; about one cellar in five is dug (only those with rooms enough to share).
        #expect(halls == 0)
        #expect(withPassages >= 2 && withPassages <= seeds * 3 / 10, "\(withPassages) of \(seeds) cellars have passages")

        // A castle has a hall in the cellar now and then.
        var castleHalls = 0
        for seed in UInt64(1)...30 {
            let answers = Self.settings(.fortress, shape: .rectangle, rooms: 32, floors: 2, cellar: true, towers: false, seed: seed * 23)
            let layout = MapGeneratorBuilder.layoutFloors(answers)
            guard let index = layout.program.stories.firstIndex(where: { $0.story == -1 }) else { continue }
            if layout.floors[index].areas.contains(where: { $0.kind == .hall }) { castleHalls += 1 }
        }
        #expect(castleHalls >= 15, "only \(castleHalls) of 30 castles have a hall in the cellar")
    }

    /// The floors of a building as they lie on the grid, before each is moved to its corner.
    private static func floorsOnTheGrid(_ answers: MapGeneratorSettings) -> (program: MapGeneratorProgram, plan: MapGeneratorBuildingComposer.Plan, floors: [Int: MapGeneratorFloor]) {
        let settings = answers.normalized()
        var random = MapGeneratorRandom(seed: settings.seed)
        let program = MapGeneratorProgramBuilder.make(settings: settings, random: &random)
        let plan = MapGeneratorBuildingComposer.makePlan(program: program, settings: settings)
        var floors: [Int: MapGeneratorFloor] = [:]
        for story in program.stories where story.story >= 0 {
            floors[story.story] = MapGeneratorBuildingComposer.compose(story: story, program: program, plan: plan, settings: settings, random: &random)
        }
        return (program, plan, floors)
    }

    @Test("A floor lies on the floor below it: every part keeps its place, and no square is outside the parts of the floor below")
    func floorsLieOnEachOther() {
        for shape in MapGeneratorBuildingShape.allCases {
            for seed in UInt64(1)...8 {
                let grid = Self.floorsOnTheGrid(Self.settings(.manor, shape: shape, rooms: 30, floors: 4, towers: seed % 2 == 0, seed: seed * 29))
                for story in grid.floors.keys.sorted() where story > 0 {
                    guard let below = grid.floors[story - 1], let floor = grid.floors[story] else { continue }
                    let parts = grid.program.stories.first { $0.story == story }?.wings.map(\.wing) ?? []
                    for wing in parts {
                        // A part that has this floor has the one below it, in the same place.
                        let lower = grid.program.stories.first { $0.story == story - 1 }?.wings.map(\.wing) ?? []
                        #expect(lower.contains(wing), "part \(wing) is on floor \(story) but not on floor \(story - 1): \(shape) \(seed)")
                    }
                    let covered = Set(below.owner.keys)
                    let outside = floor.owner.keys.filter { cell in
                        // A square outside the floor below is allowed only for a corner of a tower that was cut below and not above.
                        !covered.contains(cell) && !parts.contains { wing in
                            grid.program.wings[wing].isTower && grid.plan.rects[wing].map { $0.contains(cell) } == true
                        }
                    }
                    #expect(outside.isEmpty, "\(outside.count) squares of floor \(story) hang over floor \(story - 1): \(shape) \(seed)")
                }
            }
        }
    }

    @Test("The staircase of a part lies in the same place on every floor")
    func stairsLieOnEachOther() {
        for seed in UInt64(1)...12 {
            let grid = Self.floorsOnTheGrid(Self.settings(.fortress, rooms: 30, floors: 4, cellar: false, seed: seed * 37))
            for wing in grid.program.wings where wing.levels > 1 {
                var previous: Set<MapGeneratorCell>?
                for story in 0..<wing.levels {
                    guard let floor = grid.floors[story] else { continue }
                    let cells = Set(floor.areas.filter { grid.program.stairStacks[$0.id] == wing.id }.flatMap(\.cells))
                    #expect(!cells.isEmpty)
                    if let previous {
                        #expect(!previous.isDisjoint(with: cells), "the stairs of part \(wing.id) do not meet on floor \(story): seed \(seed)")
                    }
                    previous = cells
                }
            }
        }
    }

    @Test("A cellar only comes when it is asked for and the place is big enough")
    func cellarNeedsRooms() {
        var small = Self.settings(.house, rooms: 4, cellar: true, seed: 1)
        #expect(!small.canHaveCellar)
        #expect(!small.normalized().hasCellar)
        #expect(MapGeneratorBuilder.generate(small).stories == [0])

        small.roomCount = 8
        #expect(small.normalized().hasCellar)
        #expect(MapGeneratorBuilder.generate(small).stories == [0, -1])
        small.hasCellar = false
        #expect(MapGeneratorBuilder.generate(small).stories == [0])
    }

    @Test("Floors above the first are named by their number when there are more than two")
    func namesFloors() {
        let two = MapGeneratorBuilder.generate(Self.settings(.manor, rooms: 14, floors: 2, seed: 2))
        #expect(two.picture.storyLabels[1] == MapGeneratorStoryLabel.upper.title)
        let four = MapGeneratorBuilder.generate(Self.settings(.manor, rooms: 14, floors: 4, seed: 2))
        #expect(four.picture.storyLabels[2] == MapGeneratorStoryLabel.upperFloor(2).title)
        #expect(Set(four.picture.storyLabels.values).count == four.picture.storyLabels.count)
    }

    // MARK: - Pictures

    /// Draws samples into the folder named by `TEST_RUNNER_MAP_GENERATOR_PICTURES`, to look at them. Off by default.
    @Test("Pictures of building samples", .enabled(if: ProcessInfo.processInfo.environment["MAP_GENERATOR_PICTURES"] != nil))
    @MainActor
    func drawsSamples() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MAP_GENERATOR_PICTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let samples: [(String, MapGeneratorSettings)] = [
            ("courtyard-fortress", Self.settings(.fortress, shape: .courtyard, rooms: 28, floors: 3, cellar: true, seed: 11)),
            ("u-manor", Self.settings(.manor, shape: .uShape, rooms: 20, floors: 2, cellar: true, seed: 21)),
            ("l-tavern", Self.settings(.tavern, shape: .lShape, rooms: 12, floors: 2, seed: 31)),
            ("side-library", Self.settings(.library, shape: .sideBuildings, rooms: 16, floors: 3, seed: 41)),
            ("t-temple", Self.settings(.temple, shape: .tShape, rooms: 14, floors: 2, seed: 51)),
            ("huge-fortress", Self.settings(.fortress, rooms: 40, floors: 4, cellar: true, seed: 61)),
            ("auto-manor", Self.settings(.manor, rooms: 18, floors: 3, cellar: true, seed: 71))
        ]
        for (name, settings) in samples {
            let result = MapGeneratorBuilder.generate(settings)
            let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
            let data = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture))
            try data.write(to: folder.appending(path: "\(name).png"))
        }
    }
}
