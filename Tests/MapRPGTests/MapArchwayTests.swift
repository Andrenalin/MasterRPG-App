// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

/// Co-Master game: the ways between rooms that have no door. The map stores nothing for them, they are where the walls leave
/// two rooms open to each other.
@Suite("Map archways")
struct MapArchwayTests {
    private static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }

    private static func entry(_ coordinates: [CGPoint], _ roomType: MapRoomType = .room) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "", content: "", coordinates: coordinates, roomType: roomType)
    }

    /// Two rooms of 3 × 3 m side by side (100 units are a meter) and what stands on the line between them, as stretches of y.
    private static func neighbours(walls: [ClosedRange<CGFloat>], door: ClosedRange<CGFloat>? = nil, pixelsPerMeter: CGFloat = 100) -> Bool {
        let first = entry(rect(0, 0, 300, 300)), second = entry(rect(300, 0, 300, 300))
        func stretch(_ range: ClosedRange<CGFloat>, _ roomType: MapRoomType) -> MapEntryModel {
            entry(rect(292, range.lowerBound, 16, range.upperBound - range.lowerBound), roomType)
        }
        var entries = [first, second, entry(rect(0, -8, 600, 16), .wall)]
        entries += walls.map { stretch($0, .wall) }
        if let door { entries.append(stretch(door, .door)) }
        return MapDoorRules.roomsThroughArchways(of: first, in: entries, pixelsPerMeter: pixelsPerMeter).map(\.id) == [second.id]
    }

    @Test("A gap in the wall between two rooms is an archway")
    func gap() {
        #expect(Self.neighbours(walls: [0...75, 225...300]))
        #expect(Self.neighbours(walls: []), "no wall between them at all")
    }

    @Test("A whole wall, a door in the gap, a crack between two walls and a map without a scale are no archway")
    func noGap() {
        #expect(!Self.neighbours(walls: [0...300]))
        #expect(!Self.neighbours(walls: [0...100, 200...300], door: 100...200))
        #expect(!Self.neighbours(walls: [0...140, 160...300]))
        #expect(!Self.neighbours(walls: [0...75, 225...300], pixelsPerMeter: 0))
    }

    @Test("A map without walls has no archways")
    func noWalls() {
        let first = Self.entry(Self.rect(0, 0, 300, 300)), second = Self.entry(Self.rect(300, 0, 300, 300))
        #expect(MapDoorRules.roomsThroughArchways(of: first, in: [first, second], pixelsPerMeter: 100).isEmpty)
    }

    private static var generated: [MapGeneratorSettings] {
        var result: [MapGeneratorSettings] = []
        var seed: UInt64 = 500
        for structure in MapGeneratorStructure.allCases {
            for purpose in MapGeneratorPurpose.purposes(for: structure) {
                for roomCount in [6, 16] {
                    seed += 1
                    var settings = MapGeneratorSettings()
                    settings.structure = structure
                    settings.purpose = purpose
                    settings.roomCount = roomCount
                    settings.floors = roomCount >= 16 ? 2 : 1
                    settings.condition = MapGeneratorCondition.allCases[Int(seed) % MapGeneratorCondition.allCases.count]
                    settings.seed = seed
                    result.append(settings)
                }
            }
        }
        return result
    }

    @Test("The archways found on a generated floor are where the generator left two rooms open", arguments: generated)
    func generatedPlaces(_ settings: MapGeneratorSettings) {
        let plan = MapGeneratorBuilder.layoutFloors(settings)
        let result = MapGeneratorBuilder.generate(settings)
        let isCave = result.settings.structure == .cave
        let storyOfSurface = RoomScanLayout.stories(of: result.plan)

        for (story, floor) in zip(plan.program.stories, plan.floors) {
            // A cave has no walls inside the rock; a building is open at its doorways and between its corridors.
            var expected = Set<Set<UUID>>()
            // Smoothing also takes away thin rock: a cave may be open between areas that are up to two squares apart.
            var allowed = Set<Set<UUID>>()
            for (cell, index) in floor.owner {
                if isCave {
                    for (x, y) in (-2...2).flatMap({ x in (-2...2).map { (x, $0) } }) {
                        guard let other = floor.owner[MapGeneratorCell(x: cell.x + x, y: cell.y + y)], other != index else { continue }
                        allowed.insert([floor.areas[index].id, floor.areas[other].id])
                    }
                }
                for side in MapGeneratorSide.allCases {
                    guard let other = floor.owner[cell.moved(side)], other != index else { continue }
                    let isOpen = isCave
                        || floor.doors[MapGeneratorEdge(cell: cell, side: side)] == .opening
                        || (floor.areas[index].isPassage && floor.areas[other].isPassage)
                    if isOpen { expected.insert([floor.areas[index].id, floor.areas[other].id]) }
                }
            }

            let entries = RoomScanLayout(
                plan: RoomScanPlan(
                    rooms: result.plan.rooms.filter { $0.story == story.story },
                    surfaces: result.plan.surfaces.filter { (storyOfSurface[$0.id] ?? 0) == story.story },
                    furniture: []
                ),
                pixelsPerMeter: result.pixelsPerMeter
            ).mapEntries(joinsWalls: isCave)
            var found = Set<Set<UUID>>()
            for room in entries where room.isRoom {
                for neighbour in MapDoorRules.roomsThroughArchways(of: room, in: entries, pixelsPerMeter: result.pixelsPerMeter) {
                    found.insert([room.id, neighbour.id])
                }
            }

            let missing = expected.subtracting(found).count, extra = found.subtracting(expected).subtracting(allowed).count
            #expect(
                missing == 0 && extra == 0,
                "\(settings.purpose) \(settings.structure) seed \(settings.seed) floor \(story.story): \(missing) missing, \(extra) extra of \(expected.count)"
            )
        }
    }
}
