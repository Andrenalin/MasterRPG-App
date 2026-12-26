// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

/// The rules of the staircases of a generated place: a spiral is never mixed with another style, towers mostly have spirals, the
/// stairs of two floors match, and the highest end of stairs is at a wall.
@Suite("Map generator stair rules")
struct MapGeneratorStairRuleTests {
    private static let cell = CGFloat(MapGeneratorBuilder.cellMeters)

    private static func settings(
        _ structure: MapGeneratorStructure, _ purpose: MapGeneratorPurpose, rooms: Int, floors: Int, cellar: Bool = false, seed: UInt64
    ) -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = structure
        settings.purpose = purpose
        settings.roomCount = rooms
        settings.floors = floors
        settings.hasCellar = cellar
        settings.hasTowers = true
        settings.seed = seed
        return settings
    }

    /// One staircase on one floor: where it is and how it was built.
    private struct Member: Sendable {
        var floor: MapGeneratorFloor
        var area: MapGeneratorArea
        var stair: MapGeneratedStair
    }

    /// The stacks of a generated place, every one from the lowest floor to the highest, and whether a stack is a tower.
    private static func stacks(of answers: MapGeneratorSettings) -> [(members: [Member], isTower: Bool)] {
        let layout = MapGeneratorBuilder.layoutFloors(answers)
        let result = MapGeneratorBuilder.generate(answers)
        let program = layout.program
        let order = program.stories.indices.sorted { program.stories[$0].story < program.stories[$1].story }
        func member(_ index: Int, _ area: MapGeneratorArea) -> Member? {
            result.picture.stairs[area.id].map { Member(floor: layout.floors[index], area: area, stair: $0) }
        }
        var stacks: [(members: [Member], isTower: Bool)] = []
        if !program.stairStacks.isEmpty {
            for wing in program.wings {
                let members = order.flatMap { index in
                    layout.floors[index].areas.filter { program.stairStacks[$0.id] == wing.id }.compactMap { member(index, $0) }
                }
                if !members.isEmpty { stacks.append((members, wing.isTower)) }
            }
        } else {
            for pair in zip(order, order.dropFirst()) {
                guard let down = layout.floors[pair.0].areas.first(where: { $0.kind == .stairsDown }),
                      let up = layout.floors[pair.1].areas.first(where: { $0.kind == .stairsUp }),
                      let lower = member(pair.1, up), let upper = member(pair.0, down) else { continue }
                stacks.append(([lower, upper], false))
            }
        }
        return stacks
    }

    private struct Sample: Sendable {
        var answers: MapGeneratorSettings
        var stacks: [(members: [Member], isTower: Bool)]
    }

    /// The places most rules are checked on, generated once for all of them: generating them takes most of the suite's time.
    private static let samples: [Sample] = sampleSettings.map { Sample(answers: $0, stacks: stacks(of: $0)) }

    private static var sampleSettings: [MapGeneratorSettings] {
        var result: [MapGeneratorSettings] = []
        for seed in UInt64(1)...25 {
            result.append(settings(.building, .fortress, rooms: 30, floors: 4, cellar: true, seed: seed * 31))
            result.append(settings(.building, .manor, rooms: 22, floors: 3, cellar: true, seed: seed * 17))
            result.append(settings(.building, .tavern, rooms: 12, floors: 2, seed: seed * 13))
            result.append(settings(.building, .house, rooms: 9, floors: 3, seed: seed * 7))
            result.append(settings(.dungeon, .crypt, rooms: 14, floors: 3, seed: seed * 11))
            result.append(settings(.dungeon, .fortress, rooms: 12, floors: 2, seed: seed * 19))
        }
        return result
    }

    @Test("A spiral is never mixed with another style in the stairs of a part")
    func spiralIsNeverMixed() {
        var spirals = 0
        for sample in Self.samples {
            let answers = sample.answers
            for (members, _) in sample.stacks {
                let styles = members.map(\.stair.style)
                if styles.contains(.spiral) {
                    spirals += 1
                    #expect(styles.allSatisfy { $0 == .spiral }, "\(answers.purpose) \(answers.seed): \(styles)")
                }
            }
        }
        #expect(spirals > 10)
    }

    @Test("Four towers in five have a spiral staircase, the rest ladders, perhaps with a normal stair to the top floor")
    func towersHaveSpirals() {
        var towers = 0
        var spirals = 0
        for seed in UInt64(1)...40 {
            for (members, isTower) in Self.stacks(of: Self.settings(.building, .fortress, rooms: 36, floors: 4, seed: seed * 23)) where isTower {
                towers += 1
                let styles = members.map(\.stair.style)
                if styles.allSatisfy({ $0 == .spiral }) {
                    spirals += 1
                } else {
                    // The flights up are ladders; only the last flight (the top floor shows it again going down) may be a stair.
                    #expect(styles.dropLast(2).allSatisfy { $0 == .ladder }, "\(styles)")
                    #expect(!styles.contains(.spiral))
                    #expect([.ladder, .straight, .narrow].contains(styles.last), "\(styles)")
                    #expect(styles.last == styles[styles.count - 2])
                }
            }
        }
        #expect(towers >= 16, "only \(towers) towers")
        let share = Double(spirals) / Double(max(towers, 1))
        #expect(share > 0.65 && share < 0.93, "\(spirals) of \(towers) towers have a spiral")
    }

    @Test("The stairs of two floors match: the top floor shows the flight below it, in the same place")
    func floorsMatch() {
        for sample in Self.samples {
            let answers = sample.answers
            for (members, _) in sample.stacks where members.count >= 2 {
                let top = members[members.count - 1].stair
                let below = members[members.count - 2].stair
                #expect(top.direction == .down && below.direction == .up)
                #expect(top.height == below.height, "\(answers.structure) \(answers.purpose) \(answers.seed): heights")
                #expect(top.style == below.style, "\(answers.structure) \(answers.purpose) \(answers.seed): \(top.style) above \(below.style)")
                // Where the two rooms differ (a tower's top floor is the stairs alone, the two ends of a dungeon's stairs lie in rooms of
                // their own) the stairs are not in the same place.
                if Self.shape(members[members.count - 1]) == Self.shape(members[members.count - 2]), answers.structure == .building {
                    #expect(top.entry == below.entry && top.lane == below.lane, "\(answers.purpose) \(answers.seed): entry and lane")
                }
                // Every flight but the last is seen going up.
                #expect(members.dropLast().allSatisfy { $0.stair.direction == .up })
            }
        }
    }

    private static func shape(_ member: Member) -> CGSize {
        let box = MapGeneratorStairs.box(of: member.area, floor: member.floor)
        return CGSize(width: max(box.width, box.height), height: min(box.width, box.height))
    }

    @Test("The highest end of the stairs is at a wall, in every place that is generated")
    func highestEndIsAtAWall() {
        var checked = 0
        for sample in Self.samples {
            let answers = sample.answers
            for (members, _) in sample.stacks {
                for member in members {
                    let box = MapGeneratorStairs.box(of: member.area, floor: member.floor)
                    let layout = member.stair.layout(in: box, cell: Self.cell)
                    let isAlongX = member.stair.entry == .east || member.stair.entry == .west
                    let length = isAlongX ? box.width : box.height
                    #expect(abs(layout.span.upperBound - length) < 0.01, "\(answers.purpose) \(answers.seed) \(member.stair.style): the stairs stop \(length - layout.span.upperBound) m short of the wall")
                    checked += 1
                }
            }
        }
        #expect(checked > 100)
    }

    @Test("No door opens onto the side of the stairs in most places; the tower's own spiral is entered from where the doors are")
    func doorsAreNotInTheWay() {
        var blocked = 0
        var total = 0
        for sample in Self.samples {
            for (members, _) in sample.stacks {
                for member in members {
                    total += 1
                    if MapGeneratorStairs.doorsInTheWay(of: member.stair, in: member.area, floor: member.floor) > 0 {
                        blocked += 1
                    }
                }
            }
        }
        #expect(Double(blocked) / Double(max(total, 1)) < 0.08, "\(blocked) of \(total) stairs have a door beside them")
    }

    // MARK: - The parts of every style

    @Test("The highest tread of every style reaches the far wall, whichever way it is entered", arguments: MapGeneratorStairStyle.allCases)
    func everyStyleEndsAtTheWall(_ style: MapGeneratorStairStyle) {
        for entry in MapGeneratorSide.allCases {
            let isAlongX = entry == .east || entry == .west
            let box = isAlongX ? CGRect(x: 0, y: 0, width: 4 * Self.cell, height: 2 * Self.cell) : CGRect(x: 0, y: 0, width: 2 * Self.cell, height: 4 * Self.cell)
            for lane in [MapGeneratorStairLane.near, .far] {
                let stair = MapGeneratedStair(direction: .up, entry: entry, lane: lane, style: style, height: 2.6)
                let layout = stair.layout(in: box, cell: Self.cell)
                #expect(layout.style == style, "\(style) did not fit")
                let length = isAlongX ? box.width : box.height
                #expect(abs(layout.span.upperBound - length) < 0.01)
                if style == .ladder { continue }
                // The far edge of the highest tread along the stairs.
                func far(_ tread: MapGeneratorStairTread) -> CGFloat {
                    let along = isAlongX ? tread.width : tread.depth
                    let center = isAlongX ? tread.center.x : tread.center.y
                    let isReversed = entry == .east || entry == .south
                    return isReversed ? length - (center - along / 2) : center + along / 2
                }
                if style == .spiral { continue }
                let highest = layout.treads.max { $0.level < $1.level }
                if style != .lShaped {
                    #expect(highest.map(far).map { abs($0 - length) < 0.01 } == true, "\(style) \(entry)")
                }
                #expect(layout.treads.allSatisfy { box.insetBy(dx: -0.001, dy: -0.001).contains($0.center) })
            }
        }
    }

    @Test("The second flight of an L ends at the side wall and its landing is in the corner at the far wall")
    func lShapeEndsAtTheWalls() throws {
        let box = CGRect(x: 0, y: 0, width: 4 * Self.cell, height: 2 * Self.cell)
        for lane in [MapGeneratorStairLane.near, .far] {
            let stair = MapGeneratedStair(direction: .up, entry: .west, lane: lane, style: .lShaped, height: 2.6)
            let layout = stair.layout(in: box, cell: Self.cell)
            #expect(layout.style == .lShaped)
            let highest = try #require(layout.treads.max { $0.level < $1.level })
            let sideEdge = lane == .near ? highest.center.y + highest.depth / 2 : highest.center.y - highest.depth / 2
            #expect(abs(sideEdge - (lane == .near ? box.maxY : box.minY)) < 0.01, "the second flight stops short of the side wall")
            let landing = try #require(layout.treads.first { $0.level == layout.treads.filter { $0.center.x < box.maxX - Self.cell }.count + 1 })
            #expect(abs(landing.center.x + landing.width / 2 - box.maxX) < 0.01, "the landing is not at the far wall")
        }
    }

    @Test("A staircase seen from above is the one seen from below, with the arrow turned round")
    func downIsTheSameStairs() {
        let box = CGRect(x: 0, y: 0, width: 4 * Self.cell, height: 2 * Self.cell)
        for style in MapGeneratorStairStyle.allCases {
            var up = MapGeneratedStair(direction: .up, entry: .west, lane: .near, style: style, height: 2.6)
            let upLayout = up.layout(in: box, cell: Self.cell)
            up.direction = .down
            let downLayout = up.layout(in: box, cell: Self.cell)
            #expect(upLayout.treads == downLayout.treads && upLayout.ladder == downLayout.ladder)
            #expect(upLayout.guide == downLayout.guide.reversed())
        }
    }

    // MARK: - Portfolio

    /// Draws every style, in a tower, a manor with three floors, a cellar and a dungeon, into the folder named by
    /// `TEST_RUNNER_STAIR_PORTFOLIO`, to look at them. Off by default.
    @Test("Portfolio of the staircase styles", .enabled(if: ProcessInfo.processInfo.environment["STAIR_PORTFOLIO"] != nil))
    @MainActor
    func portfolio() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["STAIR_PORTFOLIO"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let places: [(String, MapGeneratorSettings)] = [
            ("tower", Self.settings(.building, .fortress, rooms: 24, floors: 3, seed: 101)),
            ("manor", Self.settings(.building, .manor, rooms: 14, floors: 3, cellar: true, seed: 202)),
            ("house", Self.settings(.building, .house, rooms: 8, floors: 2, seed: 303)),
            ("dungeon", Self.settings(.dungeon, .crypt, rooms: 12, floors: 3, seed: 404))
        ]
        let styles: [MapGeneratorStairStyle?] = [nil] + MapGeneratorStairStyle.allCases
        for style in styles {
            for (name, settings) in places {
                let result = MapGeneratorStairPlanner.$forcedStyle.withValue(style) { MapGeneratorBuilder.generate(settings) }
                let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
                let data = try #require(MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture))
                let label = style.map { String(describing: $0) } ?? "natural"
                try data.write(to: folder.appending(path: "\(label)-\(name).png"))
                // Where the staircases are on the picture, so that a sheet of close-ups can be cut from it.
                let boxes: [[String: Any]] = layout.rooms.compactMap { room in
                    guard let stair = result.picture.stairs[room.id], let minX = room.outline.map(\.x).min(), let maxX = room.outline.map(\.x).max(),
                          let minY = room.outline.map(\.y).min(), let maxY = room.outline.map(\.y).max() else { return nil }
                    return ["x": minX, "y": minY, "w": maxX - minX, "h": maxY - minY, "style": "\(stair.style)", "direction": "\(stair.direction)"]
                }
                try JSONSerialization.data(withJSONObject: boxes).write(to: folder.appending(path: "\(label)-\(name).json"))
            }
        }
    }
}
