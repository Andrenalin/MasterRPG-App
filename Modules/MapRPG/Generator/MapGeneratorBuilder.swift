// @copyright André Trettin

import CoreGraphics
import Foundation
import simd

/// Makes a place from the answers: the rooms and what they are for (program), where they lie (layout), the walls, doors and
/// windows (plan), and the offline texts. The same answers and seed always give the same place.
enum MapGeneratorBuilder {
    /// One square is five feet.
    static let cellMeters: Float = 1.5
    /// A square is this many pixels wide in the picture.
    static let pixelsPerMeter: CGFloat = 48
    /// Free space between two floors laid out side by side, in meters.
    static let storyGap: Float = 4

    /// The rooms of every floor on the grid, before walls, texts and plan.
    struct Layout {
        var settings: MapGeneratorSettings
        var program: MapGeneratorProgram
        /// In the order of `program.stories`, each moved so that its upper left corner is the origin.
        var floors: [MapGeneratorFloor]
        var random: MapGeneratorRandom
    }

    static func layoutFloors(_ requested: MapGeneratorSettings) -> Layout {
        let settings = requested.normalized()
        var random = MapGeneratorRandom(seed: settings.seed)
        let program = MapGeneratorProgramBuilder.make(settings: settings, random: &random)
        let recipe = MapGeneratorRecipe.recipe(for: settings.purpose, structure: settings.structure)

        var floors: [MapGeneratorFloor] = []
        for story in program.stories {
            var floor: MapGeneratorFloor
            switch settings.structure {
            case .building:
                floor = MapGeneratorBuildingLayout.layout(story: story, settings: settings, random: &random)
            case .dungeon:
                floor = MapGeneratorDungeonLayout.layout(story: story, settings: settings, gap: recipe.gap, random: &random)
            case .cave:
                floor = MapGeneratorCaveLayout.layout(story: story, settings: settings, gap: recipe.gap, random: &random)
            }
            if story.hasEntrance {
                MapGeneratorEntranceBuilder.add(to: &floor, settings: settings, random: &random)
            }
            if let bounds = floor.bounds {
                floor = floor.shifted(dx: -bounds.minX, dy: -bounds.minY)
            }
            floors.append(floor)
        }
        return Layout(settings: settings, program: program, floors: floors, random: random)
    }

    static func generate(_ requested: MapGeneratorSettings) -> MapGeneratorResult {
        let layout = layoutFloors(requested)
        let settings = layout.settings
        let program = layout.program
        let floors = layout.floors
        var random = layout.random

        // The floors side by side in the plan, in the order of their height, so that no two floors overlap.
        let pictureOrder = program.stories.indices.sorted { program.stories[$0].story < program.stories[$1].story }
        var offsets = [SIMD2<Float>](repeating: .zero, count: floors.count)
        var cursor: Float = 0
        for index in pictureOrder {
            offsets[index] = SIMD2(cursor, 0)
            let width = Float((floors[index].bounds?.maxX ?? 0) + 1) * cellMeters
            cursor += width + storyGap
        }

        // Numbers: the ground floor first, the cellar last.
        let numberingOrder = program.stories.indices.sorted { lhs, rhs in
            func key(_ story: Int) -> Int { story < 0 ? 1000 - story : story }
            return key(program.stories[lhs].story) < key(program.stories[rhs].story)
        }
        var numbers: [UUID: Int] = [:]
        var next = 1
        for index in numberingOrder {
            // The way in from outside is the first room of its floor.
            var order = Array(floors[index].areas.indices)
            if let entranceArea = floors[index].entrance?.area, let position = order.firstIndex(of: entranceArea) {
                order.remove(at: position)
                order.insert(entranceArea, at: 0)
            }
            for areaIndex in order where !floors[index].areas[areaIndex].isPassage {
                numbers[floors[index].areas[areaIndex].id] = next
                next += 1
            }
        }

        // The rooms with their offline texts.
        var textRandom = MapGeneratorRandom(seed: settings.seed ^ 0x5DEE_CE66_D1CE_4E5B)
        var rooms: [MapGeneratedRoom] = []
        var planRooms: [RoomScanPlan.Room] = []
        var surfaces: [RoomScanPlan.Surface] = []
        var stairIds: Set<UUID> = []
        var waterIds: Set<UUID> = []
        var passageIds: Set<UUID> = []
        var floorTextures: [UUID: MapGeneratorFloorTexture] = [:]

        for index in numberingOrder {
            let floor = floors[index]
            let story = program.stories[index].story
            let isTunnel = settings.structure == .cave
            for (areaIndex, area) in floor.areas.enumerated() {
                let outline = MapGeneratorOutline.largestLoop(of: area.cells).map {
                    SIMD2<Float>(Float($0.x), Float($0.y)) * cellMeters + offsets[index]
                }
                planRooms.append(RoomScanPlan.Room(id: area.id, name: "", story: story, outline: outline))

                let exits = exits(of: areaIndex, in: floor)
                let title: String
                let text: String
                if let kind = area.kind {
                    title = String(localized: kind.profile.name)
                    text = MapGeneratorTexts.description(of: kind, settings: settings, random: &textRandom)
                    if kind.profile.traits.contains(.stairs) { stairIds.insert(area.id) }
                    if kind.profile.traits.contains(.wet) { waterIds.insert(area.id) }
                    if kind == .hall || kind.profile.traits.contains(.open) { passageIds.insert(area.id) }
                } else {
                    title = isTunnel
                        ? String(localized: "Tunnel", bundle: .module)
                        : String(localized: "Corridor", bundle: .module)
                    text = ""
                    passageIds.insert(area.id)
                }
                floorTextures[area.id] = MapGeneratorFloorTexture.texture(of: area.kind, structure: settings.structure)
                let entrance = floor.entrance.flatMap { entrance in
                    entrance.area == areaIndex ? MapGeneratedEntrance(style: entrance.style, side: entrance.side) : nil
                }
                rooms.append(MapGeneratedRoom(
                    id: area.id,
                    number: area.kind == nil ? nil : numbers[area.id],
                    kind: area.kind,
                    story: story,
                    title: title,
                    text: text,
                    exits: exits,
                    entrance: entrance
                ))
            }
            surfaces += planSurfaces(of: floor, offset: offsets[index], random: &random)
        }

        // The stairs between floors.
        linkStairs(rooms: &rooms, program: program, floors: floors)

        // The rooms the game master walks through first: numbered rooms in order, then corridors.
        rooms.sort { lhs, rhs in
            switch (lhs.number, rhs.number) {
            case let (left?, right?): left < right
            case (.some, nil): true
            default: false
            }
        }

        let picture = MapGeneratorPicture(
            structure: settings.structure,
            labels: numbers.mapValues { String($0) },
            stairIds: stairIds,
            waterIds: waterIds,
            passageIds: passageIds,
            floorTextures: floorTextures,
            showsGrid: settings.showsGrid,
            storyLabels: program.stories.count > 1
                ? Dictionary(uniqueKeysWithValues: program.stories.map { ($0.story, $0.label.title) })
                : [:]
        )
        let title = MapGeneratorTexts.title(settings: settings)
        return MapGeneratorResult(
            settings: settings,
            plan: RoomScanPlan(rooms: planRooms, surfaces: surfaces),
            rooms: rooms,
            title: title,
            summary: MapGeneratorTexts.summary(settings: settings, roomCount: numbers.count, floorCount: program.stories.count),
            picture: picture,
            pixelsPerMeter: pixelsPerMeter
        )
    }

    // MARK: - Exits

    /// The ways out of area `index`: the doors of a room, one to every room it leads to; for a corridor, the two rooms it joins.
    private static func exits(of index: Int, in floor: MapGeneratorFloor) -> [MapGeneratedExit] {
        func style(_ style: MapGeneratorDoorStyle) -> MapGeneratorExitStyle {
            switch style {
            case .door: .door
            case .opening: .opening
            case .secret: .secret
            }
        }
        var result: [MapGeneratedExit] = []
        if floor.areas[index].isPassage {
            for link in floor.links where link.passage == index {
                result.append(MapGeneratedExit(roomId: floor.areas[link.first].id, side: link.firstSide, style: style(link.style)))
                result.append(MapGeneratedExit(roomId: floor.areas[link.second].id, side: link.secondSide, style: style(link.style)))
            }
            return result
        }
        var seen = Set<UUID>()
        for link in floor.links {
            let target: Int
            let side: MapGeneratorSide
            if link.first == index {
                target = link.second
                side = link.firstSide
            } else if link.second == index {
                target = link.first
                side = link.secondSide
            } else {
                continue
            }
            let id = floor.areas[target].id
            if seen.insert(id).inserted {
                result.append(MapGeneratedExit(roomId: id, side: side, style: style(link.style)))
            }
        }
        return result
    }

    /// Joins the stairs of neighbouring floors, in both directions.
    private static func linkStairs(rooms: inout [MapGeneratedRoom], program: MapGeneratorProgram, floors: [MapGeneratorFloor]) {
        let order = program.stories.indices.sorted { program.stories[$0].story < program.stories[$1].story }
        func stairs(on index: Int, kinds: [MapGeneratorKind]) -> UUID? {
            floors[index].areas.first { $0.kind.map(kinds.contains) == true }?.id
        }
        for pair in zip(order, order.dropFirst()) {
            let lowerKinds: [MapGeneratorKind] = [.staircase, .stairsDown]
            let upperKinds: [MapGeneratorKind] = [.staircase, .stairsUp]
            guard let lower = stairs(on: pair.0, kinds: lowerKinds), let upper = stairs(on: pair.1, kinds: upperKinds) else { continue }
            // A staircase of a building goes up and, from the cellar, down; a dungeon's stairs go down from the upper level.
            let isDungeon = floors[pair.0].areas.contains { $0.kind == .stairsDown }
            if let lowerIndex = rooms.firstIndex(where: { $0.id == lower }) {
                rooms[lowerIndex].exits.append(MapGeneratedExit(roomId: upper, side: nil, style: isDungeon ? .stairsDown : .stairsUp))
            }
            if let upperIndex = rooms.firstIndex(where: { $0.id == upper }) {
                rooms[upperIndex].exits.append(MapGeneratedExit(roomId: lower, side: nil, style: isDungeon ? .stairsUp : .stairsDown))
            }
        }
    }

    // MARK: - Walls, doors and windows

    private static func point(_ corner: MapGeneratorCorner, offset: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(Float(corner.x), Float(corner.y)) * cellMeters + offset
    }

    private static let wallTop: Float = 2.5
    private static let doorTop: Float = 2.1
    private static let windowBottom: Float = 0.9
    private static let windowTop: Float = 2.1

    private static func planSurfaces(of floor: MapGeneratorFloor, offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
        floor.isCave
            ? caveSurfaces(of: floor, offset: offset, random: &random)
            : gridSurfaces(of: floor, offset: offset, random: &random)
    }

    /// Straight walls along the squares: every edge between two areas, or between an area and the outside, that has no door
    /// and no window, merged into runs.
    private static func gridSurfaces(of floor: MapGeneratorFloor, offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
        var boundary = Set<MapGeneratorEdge>()
        for (cell, index) in floor.owner {
            for side in MapGeneratorSide.allCases {
                let other = floor.owner[cell.moved(side)]
                if other == index { continue }
                // A terrace is open to the outside: no wall around it, only the wall of the building.
                if other == nil, floor.areas[index].kind?.profile.traits.contains(.open) == true { continue }
                // Corridors and the halls that branch off them are open to each other.
                if let other, floor.areas[index].isPassage, floor.areas[other].isPassage { continue }
                boundary.insert(MapGeneratorEdge(cell: cell, side: side))
            }
        }
        let ordered = boundary.sorted { lhs, rhs in
            (lhs.isHorizontal ? 0 : 1, lhs.isHorizontal ? lhs.y : lhs.x, lhs.isHorizontal ? lhs.x : lhs.y)
                < (rhs.isHorizontal ? 0 : 1, rhs.isHorizontal ? rhs.y : rhs.x, rhs.isHorizontal ? rhs.x : rhs.y)
        }

        var surfaces: [RoomScanPlan.Surface] = []
        var wallEdges: [MapGeneratorEdge] = []
        for edge in ordered {
            switch floor.doors[edge] {
            case .door:
                surfaces.append(piece(.door, edge, offset, random: &random, bottom: 0, top: doorTop))
            case .opening:
                continue
            case .secret:
                wallEdges.append(edge)
            case nil:
                if floor.windows.contains(edge) {
                    surfaces.append(piece(.window, edge, offset, random: &random, bottom: windowBottom, top: windowTop))
                } else {
                    wallEdges.append(edge)
                }
            }
        }

        // Runs: neighbouring edges on one line become one wall.
        var runStart: MapGeneratorEdge?
        var runLength = 0
        func closeRun() {
            guard let start = runStart else { return }
            let end = start.isHorizontal
                ? MapGeneratorCorner(x: start.x + runLength, y: start.y)
                : MapGeneratorCorner(x: start.x, y: start.y + runLength)
            surfaces.append(RoomScanPlan.Surface(
                id: random.uuid(), kind: .wall, parentId: nil,
                start: point(start.start, offset: offset), end: point(end, offset: offset),
                bottom: 0, top: wallTop
            ))
            runStart = nil
            runLength = 0
        }
        for edge in wallEdges {
            if let start = runStart, start.isHorizontal == edge.isHorizontal {
                let continues = edge.isHorizontal
                    ? edge.y == start.y && edge.x == start.x + runLength
                    : edge.x == start.x && edge.y == start.y + runLength
                if continues {
                    runLength += 1
                    continue
                }
            }
            closeRun()
            runStart = edge
            runLength = 1
        }
        closeRun()
        return surfaces
    }

    private static func piece(
        _ kind: RoomScanPlan.SurfaceKind,
        _ edge: MapGeneratorEdge,
        _ offset: SIMD2<Float>,
        random: inout MapGeneratorRandom,
        bottom: Float,
        top: Float
    ) -> RoomScanPlan.Surface {
        RoomScanPlan.Surface(
            id: random.uuid(), kind: kind, parentId: nil,
            start: point(edge.start, offset: offset), end: point(edge.end, offset: offset),
            bottom: bottom, top: top
        )
    }

    /// Cave walls: the outline of the rock around all chambers and tunnels, smoothed along the squares.
    private static func caveSurfaces(of floor: MapGeneratorFloor, offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
        var surfaces: [RoomScanPlan.Surface] = []
        // The far end of a tunnel or opening to the outside has no wall: segments near it are left out.
        let openings = floor.openEdges.map { edge in
            SIMD2<Double>(Double(edge.start.x + edge.end.x) / 2, Double(edge.start.y + edge.end.y) / 2)
        }
        for loop in MapGeneratorOutline.loops(of: floor.owner.keys) {
            let points = MapGeneratorOutline.smoothed(loop)
            guard points.count >= 3 else { continue }
            for index in points.indices {
                let start = points[index]
                let end = points[(index + 1) % points.count]
                let from = SIMD2<Float>(Float(start.x), Float(start.y)) * cellMeters + offset
                let to = SIMD2<Float>(Float(end.x), Float(end.y)) * cellMeters + offset
                guard simd_length(to - from) >= RoomScanLayout.minimumSegmentLength else { continue }
                let middle = (start + end) / 2
                if openings.contains(where: { simd_length($0 - middle) < 0.75 }) { continue }
                surfaces.append(RoomScanPlan.Surface(id: random.uuid(), kind: .wall, parentId: nil, start: from, end: to, bottom: 0, top: wallTop))
            }
        }
        return surfaces
    }
}
