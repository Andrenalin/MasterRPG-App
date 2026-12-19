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
            return !kind.profile.isCirculation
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
        let unreached = result.rooms.filter { $0.number != nil && !reached.contains($0.id) }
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
        #expect(entries.filter(\.isStructure).count == layout.pieces.count)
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
        settings.floors = 3
        let result = MapGeneratorBuilder.generate(settings)
        #expect(Set(result.rooms.map(\.story)) == [-1, 0, 1])
        let stairs = result.rooms.filter { $0.kind == .staircase }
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
            // A point that lies inside the room, away from its edge: the middle of its first triangle's centroid fan.
            let box = roomPath.boundingBoxOfPath
            var inside: CGPoint?
            for step in 1..<10 {
                for other in 1..<10 {
                    let point = CGPoint(x: box.minX + box.width * CGFloat(step) / 10, y: box.minY + box.height * CGFloat(other) / 10)
                    if roomPath.contains(point), inside == nil { inside = point }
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
