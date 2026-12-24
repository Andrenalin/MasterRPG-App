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

    /// The order the areas of a floor are numbered in: the way in from outside first, then room after room as one walks
    /// through the doors, the nearest first and, among equally near rooms, from the top left to the bottom right. A floor
    /// without a way in from outside starts at its stairs. What no door leads to follows at the end.
    static func areaNumberingOrder(of floor: MapGeneratorFloor) -> [Int] {
        func position(_ index: Int) -> (Int, Int, Int) {
            let cells = floor.areas[index].cells
            return (cells.map(\.y).min() ?? 0, cells.map(\.x).min() ?? 0, index)
        }
        var neighbors: [Int: [Int]] = [:]
        for link in floor.links {
            // A corridor joins its two rooms: one steps through it.
            neighbors[link.first, default: []].append(link.second)
            neighbors[link.second, default: []].append(link.first)
            if let passage = link.passage {
                neighbors[passage, default: []] += [link.first, link.second]
                neighbors[link.first, default: []].append(passage)
                neighbors[link.second, default: []].append(passage)
            }
        }
        let indexes = Array(floor.areas.indices)
        let stairs = indexes.first { floor.areas[$0].kind?.profile.traits.contains(.stairs) == true }
        var starts: [Int] = []
        if let entrance = floor.entrance?.area { starts.append(entrance) }
        if let stairs { starts.append(stairs) }
        starts += indexes.filter { !floor.areas[$0].isPassage }
        var order: [Int] = []
        var seen = Set<Int>()
        for start in starts where !seen.contains(start) {
            seen.insert(start)
            var queue = [start]
            var head = 0
            while head < queue.count {
                let current = queue[head]
                head += 1
                order.append(current)
                let next = Set(neighbors[current] ?? []).filter { !seen.contains($0) }.sorted { position($0) < position($1) }
                for area in next {
                    seen.insert(area)
                    queue.append(area)
                }
            }
        }
        return order + indexes.filter { !seen.contains($0) }
    }

    static func layoutFloors(_ requested: MapGeneratorSettings) -> Layout {
        let settings = requested.normalized()
        var random = MapGeneratorRandom(seed: settings.seed)
        let program = MapGeneratorProgramBuilder.make(settings: settings, random: &random)
        let recipe = MapGeneratorRecipe.recipe(for: settings.purpose, structure: settings.structure)

        // Where the parts of a building stand: the same on every floor.
        let plan = settings.structure == .building
            ? MapGeneratorBuildingComposer.makePlan(program: program, settings: settings)
            : MapGeneratorBuildingComposer.Plan()
        // The cellar of a building is made after the floors above it: it looks at the ground floor.
        var ground: MapGeneratorCellarLayout.Ground?
        var floors = [MapGeneratorFloor](repeating: MapGeneratorFloor(), count: program.stories.count)
        let order = program.stories.indices.sorted {
            MapGeneratorResult.floorOrder(program.stories[$0].story) < MapGeneratorResult.floorOrder(program.stories[$1].story)
        }
        for index in order {
            let story = program.stories[index]
            var floor: MapGeneratorFloor
            switch settings.structure {
            case .building where story.story < 0:
                floor = MapGeneratorCellarLayout.layout(story: story, ground: ground, settings: settings, random: &random)
            case .building:
                floor = MapGeneratorBuildingComposer.compose(story: story, program: program, plan: plan, settings: settings, random: &random)
            case .dungeon:
                floor = MapGeneratorDungeonLayout.layout(story: story, settings: settings, gap: recipe.gap, random: &random)
            case .cave:
                floor = MapGeneratorCaveLayout.layout(story: story, settings: settings, gap: recipe.gap, random: &random)
            }
            if story.hasEntrance {
                MapGeneratorEntranceBuilder.add(to: &floor, settings: settings, random: &random)
            }
            if settings.structure == .building, story.story == 0, let main = plan.rects[0] {
                // The staircase of the main building, measured from its corner.
                let stair = floor.areas.filter { program.stairStacks[$0.id] == 0 }.flatMap(\.cells)
                if let minX = stair.map(\.x).min(), let maxX = stair.map(\.x).max(),
                   let minY = stair.map(\.y).min(), let maxY = stair.map(\.y).max() {
                    ground = MapGeneratorCellarLayout.Ground(
                        width: main.width, height: main.height,
                        stair: MapGeneratorRect(x: minX - main.x, y: minY - main.y, width: maxX - minX + 1, height: maxY - minY + 1)
                    )
                }
            }
            if let bounds = floor.bounds {
                floor = floor.shifted(dx: -bounds.minX, dy: -bounds.minY)
            }
            if settings.structure == .dungeon, settings.hasSealedRooms {
                MapGeneratorSealedRooms.add(to: &floor, seed: settings.seed ^ UInt64(truncatingIfNeeded: story.story &+ 17))
            }
            floors[index] = floor
        }
        // A place with secret doors has one somewhere, also when no floor had a pair of rooms to put it between.
        if settings.structure == .building, settings.hasSecretDoors, !floors.contains(where: { $0.links.contains { $0.style == .secret } }) {
            // Between two rooms if there is a pair, else a door of a hall to a room.
            search: for onlyRooms in [true, false] {
                for index in order {
                    let floor = floors[index]
                    let candidates = floor.links.indices.filter { linkIndex in
                        let link = floor.links[linkIndex]
                        guard link.style == .door, let first = floor.areas[link.first].kind, let second = floor.areas[link.second].kind else { return false }
                        let ends = [first, second]
                        if ends.contains(where: { $0 == .terrace || $0 == .staircase || $0 == .stairsUp || $0 == .stairsDown }) { return false }
                        return !onlyRooms || !ends.contains { $0.profile.isCirculation }
                    }
                    if let chosen = random.pick(candidates) {
                        floors[index].makeSecret(linkIndex: chosen)
                        break search
                    }
                }
            }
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
        let numberingOrder = program.stories.indices.sorted {
            MapGeneratorResult.floorOrder(program.stories[$0].story) < MapGeneratorResult.floorOrder(program.stories[$1].story)
        }
        var numbers: [UUID: Int] = [:]
        var next = 1
        for index in numberingOrder {
            let order = areaNumberingOrder(of: floors[index])
            for areaIndex in order where !floors[index].areas[areaIndex].isPassage {
                numbers[floors[index].areas[areaIndex].id] = next
                next += 1
            }
        }

        // How high the ceiling of every room is. A separate random, so that the layout does not depend on it.
        var heightRandom = MapGeneratorRandom(seed: settings.seed ^ 0xA5A5_1234_C0DE_F00D)
        let ceilingsOfFloors = floors.map { ceilings(of: $0, structure: settings.structure, random: &heightRandom) }

        // What stands in the rooms. A separate random, so that neither the layout nor the texts depend on it.
        var furnitureRandom = MapGeneratorRandom(seed: settings.seed ^ 0x2F0F_00D5_1DE5_B0A7)
        var inventoryRandom = MapGeneratorRandom(seed: settings.seed ^ 0x1A7E_47B0_C0FF_EE11)
        var furniture: [RoomScanPlan.Furniture] = []
        // How each staircase is built. Another separate random, so that the stairs change nothing else.
        var stairRandom = MapGeneratorRandom(seed: settings.seed ^ 0x57A1_85B0_9C3D_E7F1)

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
            // The wall of a cave is the same for all its rooms: smoothed once for the floor, not for every room.
            let caveContext = floor.isCave ? MapGeneratorCaveFloor.Context(floor: floor) : nil
            for (areaIndex, area) in floor.areas.enumerated() {
                let corners = caveContext.map { MapGeneratorCaveFloor.outline(of: area.cells, in: $0) }
                    ?? floor.outlineCorners(of: area.cells).map { SIMD2(Double($0.x), Double($0.y)) }
                let outline = corners.map { SIMD2<Float>(Float($0.x), Float($0.y)) * cellMeters + offsets[index] }
                planRooms.append(RoomScanPlan.Room(id: area.id, name: "", story: story, outline: outline))

                let exits = exits(of: areaIndex, in: floor)
                let title: String
                let text: String
                if let kind = area.kind {
                    title = MapGeneratorLanguage.string(kind.profile(in: settings.period).name)
                    text = MapGeneratorTexts.description(of: kind, settings: settings, random: &textRandom)
                    if kind.profile.traits.contains(.stairs) { stairIds.insert(area.id) }
                    if kind.profile.traits.contains(.wet) { waterIds.insert(area.id) }
                    if kind == .hall || kind.profile.traits.contains(.open) { passageIds.insert(area.id) }
                } else {
                    title = isTunnel
                        ? MapGeneratorLanguage.text("Tunnel")
                        : MapGeneratorLanguage.text("Corridor")
                    text = ""
                    passageIds.insert(area.id)
                }
                floorTextures[area.id] = MapGeneratorFloorTexture.texture(of: area.kind, settings: settings)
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
                    entrance: entrance,
                    ceiling: area.kind?.profile.traits.contains(.open) == true ? nil : ceilingsOfFloors[index][areaIndex]
                ))
            }
            surfaces += planSurfaces(of: floor, ceilings: ceilingsOfFloors[index], offset: offsets[index], random: &random).map { surface in
                var textured = surface
                textured.texture = MapGeneratorFloorTexture.texture(ofSurface: surface.kind, settings: settings)
                // Which floor the surface is on is known here; guessing it from the rooms puts a few walls on the wrong map.
                textured.story = story
                return textured
            }
            if settings.furnishes {
                var kindsByArea: [UUID: [MapFurnitureKind]] = [:]
                furniture += MapGeneratorFurnisher.furnish(
                    floor: floor, story: story, offset: offsets[index], settings: settings,
                    ceilings: ceilingsOfFloors[index], random: &furnitureRandom, kindsByArea: &kindsByArea
                )
                // What stands in a room is what its inventory is made of; the writing model may replace the list.
                for roomIndex in rooms.indices {
                    guard let kinds = kindsByArea[rooms[roomIndex].id] else { continue }
                    rooms[roomIndex].furniture = kinds
                    rooms[roomIndex].inventory = MapGeneratorTexts.inventory(of: kinds, settings: settings, random: &inventoryRandom)
                }
            }
        }

        // The stairs between floors.
        linkStairs(rooms: &rooms, program: program, floors: floors)

        // Which way each staircase leads, and its treads, every one at its own height. The stairs of a stack (one part of a building
        // on all its floors, the two ends of the stairs between two levels) are made together, so that they match.
        var stairs: [UUID: MapGeneratedStair] = [:]
        var treads: [(floorIndex: Int, areaIndex: Int, stair: MapGeneratedStair)] = []
        for group in stairStacks(program: program, floors: floors) {
            let views = group.members.map { member in
                MapGeneratorStairView(
                    floorIndex: member.floorIndex, areaIndex: member.areaIndex, area: floors[member.floorIndex].areas[member.areaIndex],
                    floor: floors[member.floorIndex], ceiling: ceilingsOfFloors[member.floorIndex][member.areaIndex]
                )
            }
            let planned = MapGeneratorStairPlanner.plan(views: views, isTower: group.isTower, settings: settings, random: &stairRandom)
            for (view, stair) in zip(views, planned) {
                stairs[view.area.id] = stair
                treads.append((view.floorIndex, view.areaIndex, stair))
            }
        }
        for item in treads.sorted(by: { ($0.floorIndex, $0.areaIndex) < ($1.floorIndex, $1.areaIndex) }) {
            furniture += MapGeneratorStairs.steps(
                of: floors[item.floorIndex].areas[item.areaIndex], stair: item.stair, story: program.stories[item.floorIndex].story,
                offset: offsets[item.floorIndex], texture: settings.structure == .building ? .planks : .flagstones
            )
        }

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
            stairs: stairs,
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
            plan: RoomScanPlan(rooms: planRooms, surfaces: surfaces, furniture: furniture),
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

    /// The staircases of the place in stacks, each from the lowest floor to the highest: the stairs of one part of a building on all
    /// its floors, the two ends of the stairs between two levels of a dungeon, or a flight of steps on its own.
    private static func stairStacks(
        program: MapGeneratorProgram, floors: [MapGeneratorFloor]
    ) -> [(members: [(floorIndex: Int, areaIndex: Int)], isTower: Bool)] {
        let order = program.stories.indices.sorted { program.stories[$0].story < program.stories[$1].story }
        var claimed = Set<UUID>()
        var groups: [(members: [(floorIndex: Int, areaIndex: Int)], isTower: Bool)] = []
        if !program.stairStacks.isEmpty {
            var members: [Int: [(floorIndex: Int, areaIndex: Int)]] = [:]
            for index in order {
                for (areaIndex, area) in floors[index].areas.enumerated() {
                    guard let stack = program.stairStacks[area.id] else { continue }
                    members[stack, default: []].append((index, areaIndex))
                    claimed.insert(area.id)
                }
            }
            for stack in members.keys.sorted() {
                groups.append((members[stack] ?? [], program.wings.first { $0.id == stack }?.isTower ?? false))
            }
        } else {
            // The stairs up of the deeper level are the bottom, the stairs down of the level above it the top.
            for pair in zip(order, order.dropFirst()) {
                guard let down = floors[pair.0].areas.firstIndex(where: { $0.kind == .stairsDown }),
                      let up = floors[pair.1].areas.firstIndex(where: { $0.kind == .stairsUp }) else { continue }
                claimed.insert(floors[pair.0].areas[down].id)
                claimed.insert(floors[pair.1].areas[up].id)
                groups.append(([(pair.1, up), (pair.0, down)], false))
            }
        }
        for index in order {
            for (areaIndex, area) in floors[index].areas.enumerated()
            where area.kind?.profile.traits.contains(.stairs) == true && !claimed.contains(area.id) {
                groups.append(([(index, areaIndex)], false))
            }
        }
        return groups
    }

    /// Joins the stairs of neighbouring floors, in both directions.
    private static func linkStairs(rooms: inout [MapGeneratedRoom], program: MapGeneratorProgram, floors: [MapGeneratorFloor]) {
        let order = program.stories.indices.sorted { program.stories[$0].story < program.stories[$1].story }
        // A building: the stairs of one part (main building, wing or tower) lead to the stairs of the same part one floor up.
        if !program.stairStacks.isEmpty {
            func stacks(on index: Int) -> [Int: UUID] {
                var result: [Int: UUID] = [:]
                for area in floors[index].areas {
                    if let stack = program.stairStacks[area.id] { result[stack] = area.id }
                }
                return result
            }
            for pair in zip(order, order.dropFirst()) {
                let lower = stacks(on: pair.0)
                let upper = stacks(on: pair.1)
                for stack in lower.keys.sorted() {
                    guard let lowerId = lower[stack], let upperId = upper[stack] else { continue }
                    if let lowerIndex = rooms.firstIndex(where: { $0.id == lowerId }) {
                        rooms[lowerIndex].exits.append(MapGeneratedExit(roomId: upperId, side: nil, style: .stairsUp))
                    }
                    if let upperIndex = rooms.firstIndex(where: { $0.id == upperId }) {
                        rooms[upperIndex].exits.append(MapGeneratedExit(roomId: lowerId, side: nil, style: .stairsDown))
                    }
                }
            }
            return
        }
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

    /// How high the ceiling of each area of a floor is, in meters, to a tenth.
    private static func ceilings(of floor: MapGeneratorFloor, structure: MapGeneratorStructure, random: inout MapGeneratorRandom) -> [Double] {
        floor.areas.map { area in
            let fallback: ClosedRange<Double> = structure == .cave ? 1.9...2.7 : 2.3...2.7
            let range = area.kind?.ceilingRange ?? fallback
            return (random.double(range) * 10).rounded() / 10
        }
    }

    private static func planSurfaces(of floor: MapGeneratorFloor, ceilings: [Double], offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
        floor.isCave
            ? caveSurfaces(of: floor, ceilings: ceilings, offset: offset, random: &random)
            : gridSurfaces(of: floor, ceilings: ceilings, offset: offset, random: &random)
    }

    /// The opening in a wall that a door or window makes: where along the square's edge it is, and how big.
    private struct Opening {
        var kind: RoomScanPlan.SurfaceKind
        var width: Float
        var bottom: Float
        var top: Float
    }

    private static func opening(
        for edge: MapGeneratorEdge, style: MapGeneratorDoorStyle?, isWindow: Bool, isGate: Bool, ceiling: Double,
        random: inout MapGeneratorRandom
    ) -> Opening? {
        let ceiling = Float(ceiling)
        if isWindow {
            let isTall = ceiling >= 4
            let sill = Float(random.double(isTall ? 1.6...2.4 : 0.8...1.1))
            let top = min(ceiling - 0.25, sill + Float(random.double(0.8...1.4)))
            guard top - sill >= 0.4 else { return nil }
            let widths: [Float] = [0.6, 0.9, 1.2]
            return Opening(kind: .window, width: widths[random.weightedIndex([1, 2, 1.5]) ?? 1], bottom: sill, top: top)
        }
        if isGate {
            return Opening(kind: .door, width: 1.3, bottom: 0, top: min(ceiling - 0.15, 2.8))
        }
        let isTall = ceiling >= 4
        let top = min(ceiling - 0.15, Float(random.double(isTall ? 2.5...3.2 : 2.0...2.3)))
        let widths: [Float] = isTall ? [1.1, 1.3] : [0.8, 0.9, 1.0, 1.2]
        return Opening(kind: .door, width: widths[random.int(0...(widths.count - 1))], bottom: 0, top: top)
    }

    /// Straight walls along the squares: every edge between two areas, or between an area and the outside, merged into runs
    /// of the same height. A door or window is a piece of its own, narrower than the square and in the middle of it, in the
    /// wall it belongs to (`parentId`), which the plan cuts open there: the wall goes on at both sides of it.
    private static func gridSurfaces(of floor: MapGeneratorFloor, ceilings: [Double], offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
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
        // The corners of round towers are walled along a diagonal, not in steps.
        if !floor.chamfers.isEmpty { boundary = boundary.filter { !floor.isCutStep($0) } }
        let ordered = boundary.sorted { lhs, rhs in
            (lhs.isHorizontal ? 0 : 1, lhs.isHorizontal ? lhs.y : lhs.x, lhs.isHorizontal ? lhs.x : lhs.y)
                < (rhs.isHorizontal ? 0 : 1, rhs.isHorizontal ? rhs.y : rhs.x, rhs.isHorizontal ? rhs.x : rhs.y)
        }
        func ceiling(of edge: MapGeneratorEdge) -> Double {
            let cells = edge.cells
            return [floor.owner[cells.first], floor.owner[cells.second]].compactMap { $0.map { ceilings[$0] } }.max() ?? 2.5
        }
        let gate = floor.entrance?.style == .gate ? floor.entranceEdge : nil
        func isGateEdge(_ edge: MapGeneratorEdge) -> Bool {
            guard let gate, !edge.isHorizontal, edge.x == gate.x else { return false }
            return abs(edge.y - gate.y) <= 1
        }

        var surfaces: [RoomScanPlan.Surface] = []
        struct Slot {
            var edge: MapGeneratorEdge
            var top: Double
            var opening: Opening?
        }
        var slots: [Slot] = []
        for edge in ordered {
            let top = ceiling(of: edge)
            switch floor.doors[edge] {
            case .door:
                slots.append(Slot(edge: edge, top: top, opening: opening(for: edge, style: .door, isWindow: false, isGate: isGateEdge(edge), ceiling: top, random: &random)))
            case .opening:
                continue
            case .secret:
                slots.append(Slot(edge: edge, top: top, opening: nil))
            case nil:
                let window = floor.windows.contains(edge)
                    ? opening(for: edge, style: nil, isWindow: true, isGate: false, ceiling: top, random: &random)
                    : nil
                slots.append(Slot(edge: edge, top: top, opening: window))
            }
        }

        // Runs: neighbouring edges on one line and of one height become one wall.
        var runStart: MapGeneratorEdge?
        var runLength = 0
        var runTop = 0.0
        var runOpenings: [(edge: MapGeneratorEdge, opening: Opening)] = []
        func closeRun() {
            guard let start = runStart else { return }
            let end = start.isHorizontal
                ? MapGeneratorCorner(x: start.x + runLength, y: start.y)
                : MapGeneratorCorner(x: start.x, y: start.y + runLength)
            let wallId = random.uuid()
            surfaces.append(RoomScanPlan.Surface(
                id: wallId, kind: .wall, parentId: nil,
                start: point(start.start, offset: offset), end: point(end, offset: offset),
                bottom: 0, top: Float(runTop)
            ))
            for item in runOpenings {
                let from = point(item.edge.start, offset: offset)
                let to = point(item.edge.end, offset: offset)
                let middle = (from + to) / 2
                let direction = simd_normalize(to - from)
                surfaces.append(RoomScanPlan.Surface(
                    id: random.uuid(), kind: item.opening.kind, parentId: wallId,
                    start: middle - direction * item.opening.width / 2, end: middle + direction * item.opening.width / 2,
                    bottom: item.opening.bottom, top: item.opening.top
                ))
            }
            runStart = nil
            runLength = 0
            runOpenings = []
        }
        for slot in slots {
            let edge = slot.edge
            if let start = runStart, start.isHorizontal == edge.isHorizontal, runTop == slot.top {
                let continues = edge.isHorizontal
                    ? edge.y == start.y && edge.x == start.x + runLength
                    : edge.x == start.x && edge.y == start.y + runLength
                if continues {
                    runLength += 1
                    if let opening = slot.opening { runOpenings.append((edge, opening)) }
                    continue
                }
            }
            closeRun()
            runStart = edge
            runLength = 1
            runTop = slot.top
            if let opening = slot.opening { runOpenings.append((edge, opening)) }
        }
        closeRun()
        for chamfer in floor.chamfers {
            let ends = chamfer.chord
            let heights = chamfer.behindCells.compactMap { cell in floor.owner[cell].map { ceilings[$0] } }
            surfaces.append(RoomScanPlan.Surface(
                id: random.uuid(), kind: .wall, parentId: nil,
                start: point(ends.0, offset: offset), end: point(ends.1, offset: offset),
                bottom: 0, top: Float(heights.max() ?? 2.5)
            ))
        }
        return surfaces
    }

    /// Cave walls: the outline of the rock around all chambers and tunnels, smoothed along the squares.
    private static func caveSurfaces(of floor: MapGeneratorFloor, ceilings: [Double], offset: SIMD2<Float>, random: inout MapGeneratorRandom) -> [RoomScanPlan.Surface] {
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
                // The rock over the nearest chamber or tunnel, a little higher or lower from one stretch of wall to the next.
                var height = 0.0
                for dx in [-0.5, 0.5] {
                    for dy in [-0.5, 0.5] {
                        let cell = MapGeneratorCell(x: Int((middle.x + dx).rounded(.down)), y: Int((middle.y + dy).rounded(.down)))
                        if let owner = floor.owner[cell] { height = max(height, ceilings[owner]) }
                    }
                }
                height = max(height, 2) * (0.88 + random.double(0...0.24))
                surfaces.append(RoomScanPlan.Surface(
                    id: random.uuid(), kind: .wall, parentId: nil, start: from, end: to, bottom: 0, top: Float((height * 10).rounded() / 10)
                ))
            }
        }
        return surfaces
    }
}
