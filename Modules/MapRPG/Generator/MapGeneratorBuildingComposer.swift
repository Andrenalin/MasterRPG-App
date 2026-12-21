// @copyright André Trettin

import Foundation

/// Puts the parts of a building together on one floor: the main building, the wings and buildings beside it, and the towers. Every
/// part is laid out alone first (`MapGeneratorBuildingLayout`, `MapGeneratorTowerLayout`), then set against the part it is attached
/// to, and the doors between the parts are made.
enum MapGeneratorBuildingComposer {
    // MARK: - Sizes

    /// The size of one part, before it is laid down: its length along the hall and its thickness.
    struct Measure: Equatable, Sendable {
        var length = 0
        var thickness = 0
    }

    /// How long each part is on its longest floor, and how thick, by part number.
    static func measure(program: MapGeneratorProgram, settings: MapGeneratorSettings) -> [Int: Measure] {
        var scratch = MapGeneratorRandom(seed: settings.seed ^ 0x6D65_6173_7572_6521)
        var result: [Int: Measure] = [:]
        for wing in program.wings where wing.isTower {
            result[wing.id] = Measure(length: wing.size, thickness: wing.size)
        }
        for story in program.stories where story.story >= 0 {
            for part in story.wings where !program.wings[part.wing].isTower {
                let floor = MapGeneratorBuildingLayout.layoutWing(
                    hub: part.hub, rooms: part.rooms, hasEntrance: false, minLength: 0, settings: settings, random: &scratch
                )
                guard let bounds = floor.bounds else { continue }
                var measure = result[part.wing] ?? Measure()
                measure.length = max(measure.length, bounds.maxX + 1)
                measure.thickness = max(measure.thickness, bounds.maxY + 1)
                result[part.wing] = measure
            }
        }
        return result
    }

    /// The least length of every part: as long as it is on its longest floor, so that the floors of a part have one length, and
    /// the parts of a U or a courtyard fit together.
    static func minimumLengths(program: MapGeneratorProgram, measures: [Int: Measure]) -> [Int: Int] {
        var lengths = measures.mapValues(\.length)
        let wings = program.wings
        let arms = wings.filter { $0.role == .side && $0.parent == 0 && $0.side == .south && $0.isVertical }
        guard let first = arms.first(where: { $0.alignment == .start }), let last = arms.first(where: { $0.alignment == .end }) else {
            return lengths
        }
        // The two arms are as long as the longer one; the main building is wide enough for both and a yard between them.
        let armLength = max(lengths[first.id] ?? 0, lengths[last.id] ?? 0)
        lengths[first.id] = armLength
        lengths[last.id] = armLength
        var width = max(lengths[0] ?? 0, (measures[first.id]?.thickness ?? 0) + (measures[last.id]?.thickness ?? 0) + 3)
        if let bar = wings.first(where: { $0.role == .side && $0.parent == first.id && $0.side == .south && !$0.isVertical }) {
            width = max(width, lengths[bar.id] ?? 0)
            lengths[bar.id] = width
        }
        lengths[0] = width
        return lengths
    }

    // MARK: - Placing

    /// Where a part of `size` goes when it is attached to `parent` on `side`.
    private static func rect(
        size: (width: Int, height: Int), attachedTo parent: MapGeneratorRect, side: MapGeneratorSide,
        alignment: MapGeneratorWingAlignment, overhang: Int
    ) -> MapGeneratorRect {
        func start(origin: Int, extent: Int, length: Int) -> Int {
            switch alignment {
            case .start: origin - overhang
            case .end: origin + extent + overhang - length
            case .center: origin + (extent - length) / 2
            }
        }
        switch side {
        case .east:
            return MapGeneratorRect(x: parent.maxX, y: start(origin: parent.y, extent: parent.height, length: size.height), width: size.width, height: size.height)
        case .west:
            return MapGeneratorRect(x: parent.x - size.width, y: start(origin: parent.y, extent: parent.height, length: size.height), width: size.width, height: size.height)
        case .south:
            return MapGeneratorRect(x: start(origin: parent.x, extent: parent.width, length: size.width), y: parent.maxY, width: size.width, height: size.height)
        case .north:
            return MapGeneratorRect(x: start(origin: parent.x, extent: parent.width, length: size.width), y: parent.y - size.height, width: size.width, height: size.height)
        }
    }

    private static func overlaps(_ first: MapGeneratorRect, _ second: MapGeneratorRect) -> Bool {
        first.x < second.maxX && second.x < first.maxX && first.y < second.maxY && second.y < first.maxY
    }

    /// How many squares of wall the two rectangles share; 0 when they do not touch.
    private static func contact(_ first: MapGeneratorRect, _ second: MapGeneratorRect) -> Int {
        if first.maxX == second.x || second.maxX == first.x {
            return max(0, min(first.maxY, second.maxY) - max(first.y, second.y))
        }
        if first.maxY == second.y || second.maxY == first.y {
            return max(0, min(first.maxX, second.maxX) - max(first.x, second.x))
        }
        return 0
    }

    private struct Placed {
        var wing: Int
        var rect: MapGeneratorRect
        var areas: Range<Int>
    }

    /// The place of a part: the one it was meant for, or the nearest that is free and touches a part that is there.
    private static func place(
        size: (width: Int, height: Int), wing: MapGeneratorWing, placed: [Placed], reserved: [MapGeneratorRect]
    ) -> MapGeneratorRect? {
        guard !placed.isEmpty else { return MapGeneratorRect(x: 0, y: 0, width: size.width, height: size.height) }
        let parent = placed.first { $0.wing == wing.parent }
        // The meant place, then the other ends of the same side, then the other sides, then the other parts.
        var candidates: [MapGeneratorRect] = []
        var carriers = placed
        if let parent { carriers = [parent] + placed.filter { $0.wing != parent.wing } }
        for (index, carrier) in carriers.enumerated() {
            let sides = index == 0 && parent != nil
                ? [wing.side] + MapGeneratorSide.allCases.filter { $0 != wing.side }
                : MapGeneratorSide.allCases
            for side in sides {
                let isMeant = index == 0 && parent != nil && side == wing.side
                if isMeant {
                    candidates.append(rect(size: size, attachedTo: carrier.rect, side: side, alignment: wing.alignment, overhang: wing.overhang))
                    candidates.append(rect(size: size, attachedTo: carrier.rect, side: side, alignment: wing.alignment, overhang: 0))
                }
                for alignment in [MapGeneratorWingAlignment.start, .end, .center] {
                    candidates.append(rect(size: size, attachedTo: carrier.rect, side: side, alignment: alignment, overhang: 0))
                }
            }
        }
        for minimum in [2, 1] {
            for candidate in candidates {
                guard !placed.contains(where: { overlaps($0.rect, candidate) }), !reserved.contains(where: { overlaps($0, candidate) }) else { continue }
                if placed.contains(where: { contact($0.rect, candidate) >= minimum }) { return candidate }
            }
        }
        return nil
    }

    // MARK: - Plan

    /// Where every part of a building stands. It is the same on every floor, so that a floor lies on the floor below it, a
    /// part keeps its size, and a tower stands where it stood.
    struct Plan: Equatable, Sendable {
        var lengths: [Int: Int] = [:]
        var thicknesses: [Int: Int] = [:]
        var rects: [Int: MapGeneratorRect] = [:]
    }

    static func makePlan(program: MapGeneratorProgram, settings: MapGeneratorSettings) -> Plan {
        let measures = measure(program: program, settings: settings)
        var plan = Plan()
        plan.lengths = minimumLengths(program: program, measures: measures)
        plan.thicknesses = measures.mapValues(\.thickness)
        var placed: [Placed] = []
        var reserved: [MapGeneratorRect] = []
        for wing in program.wings {
            let length = plan.lengths[wing.id] ?? wing.size
            let thickness = plan.thicknesses[wing.id] ?? wing.size
            let size = wing.isTower || !wing.isVertical ? (width: length, height: thickness) : (width: thickness, height: length)
            guard let rect = place(size: size, wing: wing, placed: placed, reserved: reserved) else { continue }
            placed.append(Placed(wing: wing.id, rect: rect, areas: 0..<0))
            plan.rects[wing.id] = rect
            // The ground in front of the way in stays free.
            if wing.role == .main { reserved.append(MapGeneratorRect(x: rect.x - 3, y: rect.y, width: 3, height: rect.height)) }
        }
        return plan
    }

    // MARK: - Composing

    /// One floor of a building: every part of it that has this floor, in its place of the plan, joined by doors.
    static func compose(
        story: MapGeneratorStoryProgram,
        program: MapGeneratorProgram,
        plan: Plan,
        settings: MapGeneratorSettings,
        random: inout MapGeneratorRandom
    ) -> MapGeneratorFloor {
        var floor = MapGeneratorFloor()
        var placed: [Placed] = []
        var towers: [(wing: MapGeneratorWing, rect: MapGeneratorRect)] = []
        var towerAreas: Set<Int> = []

        for part in story.wings {
            let wing = program.wings[part.wing]
            guard let rect = plan.rects[wing.id] else { continue }
            let touching = placed.filter { contact($0.rect, rect) > 0 }
            // Joined to the part it belongs to, or to the one it shares the longest wall with.
            let partner = touching.first { $0.wing == wing.parent } ?? touching.max { contact($0.rect, rect) < contact($1.rect, rect) }

            if wing.isTower {
                // The side that faces the part it stands at, and which end of it is free: the same on every floor.
                let anchor = wing.parent.flatMap { plan.rects[$0] }.flatMap { contact($0, rect) > 0 ? $0 : nil }
                    ?? plan.rects.sorted { $0.key < $1.key }.map(\.value).first { $0 != rect && contact($0, rect) > 0 }
                let facing = anchor.map { facingSide(of: rect, towards: $0) }
                var stairAtLowEnd = true
                if let anchor, let facing {
                    let low = facing.isHorizontal ? rect.x < anchor.x : rect.y < anchor.y
                    let high = facing.isHorizontal ? rect.maxX > anchor.maxX : rect.maxY > anchor.maxY
                    stairAtLowEnd = low ? false : (high ? true : true)
                }
                let tower = MapGeneratorTowerLayout.layout(
                    rooms: part.rooms, rect: rect, facing: facing, stairAtLowEnd: stairAtLowEnd, settings: settings, random: &random
                )
                let areas = floor.append(tower)
                towerAreas.formUnion(areas)
                placed.append(Placed(wing: wing.id, rect: rect, areas: areas))
                towers.append((wing, rect))
                if let partner { connect(&floor, areas, partner.areas, settings: settings, random: &random) }
                continue
            }

            var wingFloor = MapGeneratorBuildingLayout.layoutWing(
                hub: part.hub,
                rooms: part.rooms,
                hasEntrance: story.hasEntrance && wing.role == .main,
                minLength: plan.lengths[wing.id] ?? 0,
                minThickness: plan.thicknesses[wing.id] ?? 0,
                settings: settings,
                random: &random
            )
            if wing.isVertical { wingFloor = wingFloor.transposed() }
            let areas = floor.append(wingFloor.shifted(dx: rect.x, dy: rect.y))
            placed.append(Placed(wing: wing.id, rect: rect, areas: areas))
            if let partner { connect(&floor, areas, partner.areas, settings: settings, random: &random) }
        }

        // The corners of round towers, where nothing is in the way.
        for tower in towers where tower.wing.isRound {
            let length = tower.wing.size <= 5 ? 1 : (tower.wing.size <= 7 ? 2 : 3)
            let rect = tower.rect
            let corners: [(MapGeneratorCorner, Int, Int)] = [
                (MapGeneratorCorner(x: rect.x, y: rect.y), 1, 1),
                (MapGeneratorCorner(x: rect.maxX, y: rect.y), -1, 1),
                (MapGeneratorCorner(x: rect.x, y: rect.maxY), 1, -1),
                (MapGeneratorCorner(x: rect.maxX, y: rect.maxY), -1, -1)
            ]
            for (corner, dx, dy) in corners {
                floor.cut(MapGeneratorChamfer(corner: corner, dx: dx, dy: dy, length: length))
            }
        }
        if story.story >= 0 {
            floor.addWindows(excluding: towerAreas)
            floor.addTowerWindows(of: towerAreas)
        }
        return floor
    }

    /// The side of `rect` that faces `other`, which it touches.
    private static func facingSide(of rect: MapGeneratorRect, towards other: MapGeneratorRect) -> MapGeneratorSide {
        if rect.x == other.maxX { return .west }
        if rect.maxX == other.x { return .east }
        if rect.y == other.maxY { return .north }
        return .south
    }

    // MARK: - Doors between parts

    /// A door in the wall two parts share: between halls when they have some, never into a staircase when a room is there.
    private static func connect(
        _ floor: inout MapGeneratorFloor, _ first: Range<Int>, _ second: Range<Int>,
        settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) {
        func weight(_ index: Int) -> Int {
            guard let kind = floor.areas[index].kind else { return 1 }
            if kind.profile.traits.contains(.stairs) { return 0 }
            return kind.profile.isCirculation ? 3 : 1
        }
        var best: [(cell: MapGeneratorCell, side: MapGeneratorSide)] = []
        var bestScore = -1
        var hallToHall = false
        for index in first {
            for cell in floor.areas[index].cells.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
                for side in MapGeneratorSide.allCases {
                    guard let other = floor.owner[cell.moved(side)], second.contains(other) else { continue }
                    let edge = MapGeneratorEdge(cell: cell, side: side)
                    guard floor.doors[edge] == nil, floor.entranceEdge != edge else { continue }
                    let score = weight(index) + weight(other)
                    if score > bestScore {
                        bestScore = score
                        best = []
                        hallToHall = weight(index) == 3 && weight(other) == 3
                    }
                    if score == bestScore { best.append((cell, side)) }
                }
            }
        }
        guard let chosen = random.pick(best) else { return }
        let style: MapGeneratorDoorStyle = hallToHall && random.chance(0.6)
            ? .opening
            : (random.chance(settings.condition.openingChance) ? .opening : .door)
        floor.addDoor(from: chosen.cell, side: chosen.side, style: style)
    }
}
