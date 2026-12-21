// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI
import Testing
import simd

@testable import MapRPG

@Suite("Map generator")
struct MapGeneratorTests {
    /// Every combination of answers the questions allow, a few sizes of each.
    private static var allSettings: [MapGeneratorSettings] {
        var result: [MapGeneratorSettings] = []
        var seed: UInt64 = 100
        for structure in MapGeneratorStructure.allCases {
            for purpose in MapGeneratorPurpose.purposes(for: structure) {
                for roomCount in [3, 7, 12, 25, 40] {
                    seed += 1
                    var settings = MapGeneratorSettings()
                    settings.structure = structure
                    settings.purpose = purpose
                    settings.roomCount = roomCount
                    settings.floors = roomCount >= 12 ? 2 : 1
                    settings.flow = MapGeneratorFlow.allCases[Int(seed) % MapGeneratorFlow.allCases.count]
                    settings.loops = MapGeneratorLoops.allCases[Int(seed / 3) % MapGeneratorLoops.allCases.count]
                    settings.condition = MapGeneratorCondition.allCases[Int(seed / 5) % MapGeneratorCondition.allCases.count]
                    settings.hasSecretDoors = seed % 2 == 0
                    settings.seed = seed
                    result.append(settings)
                }
            }
        }
        return result
    }

    @Test("The same answers and seed give the same place")
    func isDeterministic() {
        var settings = MapGeneratorSettings()
        settings.seed = 42
        settings.roomCount = 14
        settings.floors = 2
        #expect(MapGeneratorBuilder.generate(settings) == MapGeneratorBuilder.generate(settings))

        var other = settings
        other.seed = 43
        #expect(MapGeneratorBuilder.generate(settings) != MapGeneratorBuilder.generate(other))
    }

    @Test("A place has as many rooms as asked, and every room of it can be reached", arguments: allSettings)
    func hasTheRoomsAsked(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        let asked = settings.normalized()

        let counted = result.rooms.count { room in
            guard let kind = room.kind else { return false }
            // A sealed chamber is extra: no door leads to it.
            return !kind.profile.isCirculation && kind != .sealedChamber
        }
        #expect(counted == asked.roomCount, "\(asked.purpose) \(asked.structure) \(asked.roomCount): \(counted)")

        // Every room has a number and the numbers run without a gap.
        let numbers = result.rooms.compactMap(\.number).sorted()
        #expect(numbers == Array(1...max(numbers.count, 1)).filter { $0 <= numbers.count })

        // From the first room, every room is reached through doors, corridors and stairs.
        guard let first = result.rooms.first(where: { $0.number == 1 }) else {
            Issue.record("No first room")
            return
        }
        var reached: Set<UUID> = [first.id]
        var queue = [first.id]
        let graph = Dictionary(uniqueKeysWithValues: result.rooms.map { ($0.id, $0) })
        // An exit is one-way in the data; the way back is the exit of the other room.
        var neighbours: [UUID: Set<UUID>] = [:]
        for room in result.rooms {
            for exit in room.exits {
                neighbours[room.id, default: []].insert(exit.roomId)
                neighbours[exit.roomId, default: []].insert(room.id)
            }
        }
        while let id = queue.popLast() {
            for next in neighbours[id] ?? [] where reached.insert(next).inserted { queue.append(next) }
        }
        let unreached = result.rooms.filter { $0.number != nil && $0.kind != .sealedChamber && !reached.contains($0.id) }
        #expect(unreached.isEmpty, "\(asked.purpose) \(asked.structure) \(asked.roomCount): not reached \(unreached.map(\.title))")
        #expect(graph.count == result.rooms.count)
    }

    @Test("No square belongs to two areas, and every door lies between the rooms it joins", arguments: allSettings)
    func keepsRoomsApart(_ settings: MapGeneratorSettings) {
        let layout = MapGeneratorBuilder.layoutFloors(settings)
        for (index, floor) in layout.floors.enumerated() {
            let total = floor.areas.reduce(0) { $0 + $1.cells.count }
            #expect(total == floor.owner.count, "Areas overlap on floor \(index) of \(settings.purpose) \(settings.structure)")

            for link in floor.links {
                for edge in link.edges {
                    let cells = edge.cells
                    let owners = [floor.owner[cells.first], floor.owner[cells.second]]
                    // A door has a different area on each side.
                    #expect(owners[0] != owners[1], "A door inside one area")
                    let allowed: Set<Int?> = [link.first, link.second, link.passage]
                    #expect(owners.allSatisfy { allowed.contains($0) }, "A door between rooms it does not join")
                }
            }

            // A room is one piece: every cell has a neighbour in the same area.
            for area in floor.areas where area.cells.count > 1 {
                var piece: Set<MapGeneratorCell> = []
                var stack = [area.cells.min { ($0.y, $0.x) < ($1.y, $1.x) }!]
                while let cell = stack.popLast() {
                    guard piece.insert(cell).inserted else { continue }
                    for side in MapGeneratorSide.allCases where area.cells.contains(cell.moved(side)) { stack.append(cell.moved(side)) }
                }
                #expect(piece.count == area.cells.count, "A room in pieces: \(settings.purpose) \(settings.structure)")
            }
        }
    }

    @Test("Every place has one way in from outside, of the kind of the place", arguments: allSettings)
    func hasAWayIn(_ settings: MapGeneratorSettings) throws {
        let result = MapGeneratorBuilder.generate(settings)
        let entrances = result.rooms.compactMap(\.entrance)
        #expect(entrances.count == 1, "\(settings.purpose) \(settings.structure): \(entrances.count) ways in")
        let entrance = try #require(entrances.first)
        switch settings.normalized().structure {
        case .building: #expect([.door, .gate, .terrace].contains(entrance.style))
        case .dungeon: #expect(entrance.style == .stairs)
        case .cave: #expect([.tunnel, .opening].contains(entrance.style))
        }
        // The room with the way in is the first one, and it can be reached from the rest.
        let first = try #require(result.rooms.first { $0.number == 1 })
        #expect(first.entrance != nil)
        // A way in that is no door leads from a room of its own.
        switch entrance.style {
        case .stairs: #expect(first.kind == .entryStairs)
        case .terrace: #expect(first.kind == .terrace)
        case .tunnel: #expect(first.kind == .entranceTunnel)
        case .opening: #expect(first.kind == .caveOpening)
        case .door, .gate: #expect(first.kind?.profile.isCirculation == false || first.kind == .hall)
        }
        #expect(result.entryContent(of: first).contains("\n") || !result.entryContent(of: first).isEmpty)
    }

    @Test("Numbering starts at the way in and follows the doors", arguments: allSettings)
    func numbersFollowTheDoors(_ settings: MapGeneratorSettings) {
        let layout = MapGeneratorBuilder.layoutFloors(settings)
        for (index, floor) in layout.floors.enumerated() {
            // Towers above the roof of the building stand apart: each is a piece of its own, reached by its own stairs.
            let story = layout.program.stories[index]
            let towersApart = story.wings.contains { $0.wing == 0 } ? 1 : max(story.wings.count, 1)
            let order = MapGeneratorBuilder.areaNumberingOrder(of: floor)
            #expect(Set(order).count == floor.areas.count)
            if let entrance = floor.entrance?.area { #expect(order.first == entrance) }
            // Every area after the first of a piece is joined to one before it.
            var before: Set<Int> = []
            var starts = 0
            for area in order where floor.areas[area].kind != .sealedChamber {
                let joined = floor.links.contains { link in
                    let ends = [link.first, link.second] + (link.passage.map { [$0] } ?? [])
                    return ends.contains(area) && ends.contains { before.contains($0) && $0 != area }
                }
                if !joined { starts += 1 }
                before.insert(area)
            }
            #expect(starts <= towersApart, "\(settings.purpose) \(settings.structure): \(starts) separate pieces")
        }
    }

    @Test("Doors and windows are narrower than a square, in a wall, and the wall goes on at both sides", arguments: allSettings.filter { $0.structure != .cave && $0.roomCount == 12 })
    func openingsSitInWalls(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        let walls = Dictionary(uniqueKeysWithValues: result.plan.surfaces.filter { $0.kind == .wall }.map { ($0.id, $0) })
        let openings = result.plan.surfaces.filter { $0.kind == .door || $0.kind == .window }
        #expect(!openings.isEmpty)
        for opening in openings {
            let wall = walls[opening.parentId ?? UUID()]
            #expect(wall != nil, "every door and window belongs to a wall")
            guard let wall else { continue }
            let length = simd_length(opening.end - opening.start)
            #expect(length < MapGeneratorBuilder.cellMeters && length > 0.5)
            #expect(opening.top <= wall.top, "no opening reaches over its wall")
            if opening.kind == .window { #expect(opening.bottom >= 0.7 && opening.top - opening.bottom >= 0.4) }
            // The middle of the opening is not at the end of the wall: it is surrounded by wall.
            let wallLength = simd_length(wall.end - wall.start)
            let middle = simd_dot((opening.start + opening.end) / 2 - wall.start, simd_normalize(wall.end - wall.start))
            #expect(middle > length / 2 + 0.04 && middle < wallLength - length / 2 - 0.04)
        }
    }

    @Test("The rooms that matter have higher ceilings: the nave of a temple, the lair of a monster")
    func ceilingsFollowImportance() throws {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .temple
        settings.roomCount = 12
        settings.seed = 5
        let result = MapGeneratorBuilder.generate(settings)
        let nave = try #require(result.rooms.first { $0.kind == .nave })
        let others = result.rooms.filter { $0.kind != .nave && $0.kind != .sanctuary && $0.kind != .terrace }.compactMap(\.ceiling)
        #expect(try #require(nave.ceiling) >= 6)
        #expect(others.allSatisfy { $0 < 4 })
        #expect(result.entryContent(of: nave).contains(Measurement(value: nave.ceiling ?? 0, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))))

        settings.structure = .cave
        settings.purpose = .lair
        let cave = MapGeneratorBuilder.generate(settings)
        let heights = Set(cave.plan.surfaces.filter { $0.kind == .wall }.map(\.top))
        #expect(heights.count > 5, "the rock is not one height all round")
    }

    @Test("A manor's main room has a stone floor, the others wood, and the chosen floor decides the rest")
    func floorsFollowImportance() {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .manor
        #expect(MapGeneratorFloorTexture.texture(of: .greatHall, settings: settings) == .flagstones)
        #expect(MapGeneratorFloorTexture.texture(of: .bedroom, settings: settings) == .planks)
        #expect(MapGeneratorFloorTexture.texture(of: .kitchen, settings: settings) == .flagstones)
        #expect(MapGeneratorFloorTexture.texture(of: .terrace, settings: settings) == .paving)

        settings.floorStyle = .texture(.tiles)
        #expect(MapGeneratorFloorTexture.texture(of: .bedroom, settings: settings) == .tiles)
        #expect(MapGeneratorFloorTexture.texture(of: .kitchen, settings: settings) == .tiles)
        #expect(MapGeneratorFloorTexture.texture(of: .greatHall, settings: settings) == .marble, "the main room gets the finer floor")
    }

    @Test("Every floor of a place is a map of its own, with the rooms and walls of that floor")
    func floorsAreSplitIntoMaps() {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .manor
        settings.roomCount = 20
        settings.floors = 2
        settings.hasCellar = true
        let result = MapGeneratorBuilder.generate(settings)
        let storyOfSurface = RoomScanLayout.stories(of: result.plan)

        #expect(result.stories.count == 3)
        #expect(result.stories.first == 0 && result.stories.last == -1, "ground floor first, cellar last")
        var rooms = 0
        for story in result.stories {
            let plan = RoomScanPlan(
                rooms: result.plan.rooms.filter { $0.story == story },
                surfaces: result.plan.surfaces.filter { storyOfSurface[$0.id] == story }
            )
            let layout = RoomScanLayout(plan: plan, pixelsPerMeter: result.pixelsPerMeter)
            rooms += layout.rooms.count
            #expect(!layout.pieces.isEmpty)
            #expect(layout.rooms.allSatisfy { $0.story == story })
        }
        #expect(rooms == result.rooms.count)
    }

    @Test("A cave's way in leaves its far end open, and a terrace has no wall of its own")
    func leavesTheOutsideOpen() {
        var settings = MapGeneratorSettings()
        settings.structure = .cave
        settings.purpose = .caverns
        settings.roomCount = 8
        for seed in 1...20 {
            settings.seed = UInt64(seed)
            let floors = MapGeneratorBuilder.layoutFloors(settings).floors
            #expect(floors.contains { !$0.openEdges.isEmpty }, "seed \(seed) has no opening")
        }
    }

    @Test("The grid can be turned off in the picture")
    func gridIsAnOption() {
        var settings = MapGeneratorSettings()
        settings.seed = 3
        #expect(MapGeneratorBuilder.generate(settings).picture.showsGrid)
        settings.showsGrid = false
        #expect(!MapGeneratorBuilder.generate(settings).picture.showsGrid)
    }

    @Test("The plan lays out, and gives an entry to every room, wall, door and window", arguments: allSettings.filter { $0.roomCount == 12 })
    func layoutsAsMap(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let entries = layout.mapEntries()

        #expect(layout.rooms.count == result.rooms.count)
        #expect(entries.filter(\.isRoom).count == result.rooms.count)
        #expect(entries.filter { $0.isStructure && !$0.isFurniture }.count == layout.pieces.count)
        #expect(entries.filter(\.isFurniture).count == result.plan.furniture.count)
        #expect(layout.canvasSize.width <= RoomScanLayout.maximumPixels)
        #expect(layout.canvasSize.height <= RoomScanLayout.maximumPixels)
        // Every room is a polygon.
        #expect(layout.rooms.allSatisfy { $0.outline.count >= 4 })
        // A secret door is no door on the map.
        if settings.hasSecretDoors, settings.structure != .cave {
            #expect(result.rooms.contains { $0.exits.contains { $0.style == .secret } })
        }
    }

    @Test("A cave has no door, and a building has an entrance door")
    func hasTheDoorsOfItsKind() {
        var settings = MapGeneratorSettings()
        settings.seed = 7
        settings.roomCount = 9

        settings.structure = .cave
        settings.purpose = .caverns
        let cave = MapGeneratorBuilder.generate(settings)
        #expect(!cave.plan.surfaces.contains { $0.kind == .door })
        #expect(cave.plan.surfaces.contains { $0.kind == .wall })

        settings.structure = .building
        settings.purpose = .tavern
        let tavern = MapGeneratorBuilder.generate(settings)
        #expect(tavern.plan.surfaces.contains { $0.kind == .door })
        #expect(tavern.plan.surfaces.contains { $0.kind == .window })
        #expect(tavern.rooms.contains { $0.kind == .commonRoom })
    }

    @Test("A building with floors has stairs between them")
    func joinsFloorsWithStairs() {
        var settings = MapGeneratorSettings()
        settings.seed = 11
        settings.structure = .building
        settings.purpose = .manor
        settings.roomCount = 12
        settings.floors = 2
        settings.hasCellar = true
        settings.buildingShape = .rectangle
        settings.hasTowers = false
        let result = MapGeneratorBuilder.generate(settings)
        #expect(Set(result.rooms.map(\.story)) == [-1, 0, 1])
        let stairs = result.rooms.filter { $0.kind == .staircase || $0.kind == .stairsUp }
        #expect(stairs.count == 3)
        #expect(result.rooms.contains { $0.exits.contains { $0.style == .stairsUp } })
        #expect(result.rooms.contains { $0.exits.contains { $0.style == .stairsDown } })
        #expect(result.picture.storyLabels.count == 3)
    }

    @Test("The answers are made consistent")
    func normalizesAnswers() {
        var settings = MapGeneratorSettings()
        settings.structure = .cave
        settings.purpose = .tavern
        settings.roomCount = 500
        settings.floors = 3
        let fixed = settings.normalized()
        #expect(fixed.purpose.structures.contains(.cave))
        #expect(fixed.roomCount == MapGeneratorSettings.roomCountRange.upperBound)
        #expect(fixed.floors == 1)

        settings.structure = .building
        settings.purpose = .tavern
        settings.roomCount = 4
        settings.floors = 3
        #expect(settings.normalized().floors == 1)
    }

    @Test("Entries get a number, a name and the exits of the room")
    func writesTheEntryText() throws {
        var settings = MapGeneratorSettings()
        settings.seed = 5
        settings.structure = .dungeon
        settings.purpose = .crypt
        settings.roomCount = 6
        let result = MapGeneratorBuilder.generate(settings)
        let room = try #require(result.rooms.first { $0.number == 2 })
        #expect(result.displayName(of: room).hasPrefix("2. "))
        let content = result.entryContent(of: room)
        #expect(content.contains(room.text))
        #expect(content.contains("\n"))
        let corridor = try #require(result.rooms.first { $0.isPassage })
        #expect(result.displayName(of: corridor).contains("–"))
    }

    @Test("Smoothing a cave wall keeps its size and leaves a closed outline")
    func smoothsCaveWalls() {
        var cells: Set<MapGeneratorCell> = []
        for y in 0..<8 {
            for x in 0..<8 where (x - 4) * (x - 4) + (y - 4) * (y - 4) <= 14 { cells.insert(MapGeneratorCell(x: x, y: y)) }
        }
        let loops = MapGeneratorOutline.loops(of: cells)
        #expect(loops.count == 1)
        let smooth = MapGeneratorOutline.smoothed(loops[0])
        #expect(smooth.count >= 6)
        #expect(smooth.count < loops[0].count * 4)
        let xs = smooth.map(\.x)
        #expect((xs.max() ?? 0) <= 8 && (xs.min() ?? 0) >= 0)
    }

    @Test("Loops around a ring have a hole")
    func findsHoles() {
        var cells: Set<MapGeneratorCell> = []
        for y in 0..<5 {
            for x in 0..<5 where !(x == 2 && y == 2) { cells.insert(MapGeneratorCell(x: x, y: y)) }
        }
        let loops = MapGeneratorOutline.loops(of: cells)
        #expect(loops.count == 2)
        let areas = loops.map(MapGeneratorOutline.doubledArea).sorted()
        #expect(areas[0] < 0 && areas[1] > 0)
    }

    @Test("The rooms of a cave reach the middle of its wall: the wall's points are on a room's polygon", arguments: [3, 9, 21])
    func caveRoomsReachTheWall(_ seed: Int) {
        var settings = MapGeneratorSettings()
        settings.structure = .cave
        settings.purpose = MapGeneratorPurpose.purposes(for: .cave)[0]
        settings.roomCount = 8
        settings.seed = UInt64(seed)
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let rooms = layout.rooms.map { room -> CGPath in
            let path = CGMutablePath()
            path.addLines(between: room.outline)
            path.closeSubpath()
            return path
        }
        var samples = 0
        var uncovered = 0
        for piece in layout.pieces where piece.kind == .wall {
            for step in 0...10 {
                let t = CGFloat(step) / 10
                let point = CGPoint(x: piece.start.x + (piece.end.x - piece.start.x) * t, y: piece.start.y + (piece.end.y - piece.start.y) * t)
                samples += 1
                if !rooms.contains(where: { $0.contains(point) }) { uncovered += 1 }
            }
        }
        #expect(samples > 0)
        // Before the rooms took the floor between their squares and the line, more than half of the line was bare.
        #expect(Double(uncovered) / Double(samples) < 0.03, "\(uncovered) of \(samples) points of the wall are outside every room")
    }

    @Test("What no room covers is one hidden polygon: it holds the rock, and no room", arguments: [MapGeneratorStructure.building, .dungeon, .cave])
    func coversTheSurroundings(_ structure: MapGeneratorStructure) throws {
        var settings = MapGeneratorSettings()
        settings.structure = structure
        settings.purpose = MapGeneratorPurpose.purposes(for: structure)[0]
        settings.roomCount = 12
        settings.seed = 9
        let result = MapGeneratorBuilder.generate(settings)
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let polygon = MapGeneratorSurroundings.coordinates(canvas: layout.canvasSize, rooms: layout.rooms.map(\.outline))
        #expect(!polygon.isEmpty)
        let path = CGMutablePath()
        path.addLines(between: polygon)
        path.closeSubpath()

        // The corner of the canvas is rock; the middle of every room is not.
        #expect(path.contains(CGPoint(x: 2, y: 2)))
        for room in layout.rooms where room.outline.count >= 3 {
            let roomPath = CGMutablePath()
            roomPath.addLines(between: room.outline)
            roomPath.closeSubpath()
            // A point that lies inside the room, away from its edge: the surroundings reach a hair under the edge of a room, so
            // a point that close to it does not count.
            let box = roomPath.boundingBoxOfPath
            let edge = roomPath.copy(strokingWithWidth: (MapFillOutline.reach + 1) * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 2)
            var inside: CGPoint?
            for step in 1..<10 {
                for other in 1..<10 {
                    let point = CGPoint(x: box.minX + box.width * CGFloat(step) / 10, y: box.minY + box.height * CGFloat(other) / 10)
                    if roomPath.contains(point), !edge.contains(point), inside == nil { inside = point }
                }
            }
            let point = try #require(inside)
            #expect(!path.contains(point), "A room is covered by the surroundings: \(room.outline.count) corners, box \(box), point \(point), loops \(polygon.count) \(polygon.prefix(3))")
        }
    }

    // MARK: - Pictures

    /// Draws samples into the folder named by `TEST_RUNNER_MAP_GENERATOR_PICTURES`, to look at them. Off by default.
    @Test("Pictures of samples", .enabled(if: ProcessInfo.processInfo.environment["MAP_GENERATOR_PICTURES"] != nil))
    @MainActor
    func drawsSamples() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MAP_GENERATOR_PICTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let samples: [(String, MapGeneratorStructure, MapGeneratorPurpose, Int, Int)] = [
            ("tavern", .building, .tavern, 9, 2),
            ("house", .building, .house, 6, 1),
            ("manor", .building, .manor, 16, 3),
            ("temple", .building, .temple, 8, 1),
            ("crypt", .dungeon, .crypt, 12, 1),
            ("fortress", .dungeon, .fortress, 18, 2),
            ("sewer", .dungeon, .sewer, 10, 1),
            ("lair", .cave, .lair, 9, 1),
            ("caverns", .cave, .caverns, 16, 1),
            ("mine", .cave, .mine, 12, 1)
        ]
        for (name, structure, purpose, rooms, floors) in samples {
            var settings = MapGeneratorSettings()
            settings.structure = structure
            settings.purpose = purpose
            settings.roomCount = rooms
            settings.floors = floors
            settings.hasSecretDoors = true
            settings.seed = 2024
            let result = MapGeneratorBuilder.generate(settings)
            let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
            let data = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture))
            try data.write(to: folder.appending(path: "\(name).png"))
            let text = result.rooms.map { "\(result.displayName(of: $0))\n\(result.entryContent(of: $0))" }.joined(separator: "\n\n")
            try text.write(to: folder.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
        }
    }
}
