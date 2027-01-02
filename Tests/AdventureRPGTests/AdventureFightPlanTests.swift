// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG
import CoreRPG
@testable import GeneratorRPG
@testable import MapRPG

/// Not every room of a Solo Game's place holds a fight.
@Suite("Solo Game fight plan")
struct AdventureFightPlanTests {
    /// Ten rooms to stay in and a hall.
    private static let rooms = (1...11).map { number in
        MapPlaceRoom(id: UUID(), number: number, kind: "chamber", name: "Room \(number)", isPassage: number == 11, story: 0)
    }

    private static func encounters(in numbers: some Sequence<Int>) -> AdventureEncounterResult {
        AdventureEncounterResult(
            rooms: Dictionary(uniqueKeysWithValues: numbers.map {
                ($0, AdventureEncounterResult.Room(creatures: [.init(source: .new("Rat"), count: 2)], loot: "Coins"))
            }),
            newCreatures: ["Rat": "A big rat."]
        )
    }

    private static func fighting(_ result: AdventureEncounterResult) -> [Int] {
        result.rooms.filter { !$0.value.creatures.isEmpty }.keys.sorted()
    }

    @Test("The danger says how many rooms hold a fight, whether the writer filled all rooms or one",
          arguments: [(AdventureGeneratorDanger.easy, 2), (.moderate, 3), (.dangerous, 5), (.deadly, 7)])
    func share(danger: AdventureGeneratorDanger, count: Int) {
        var full = Self.encounters(in: 1...10)
        AdventureFightPlan.apply(to: &full, rooms: Self.rooms, danger: danger, seed: 3)
        #expect(Self.fighting(full).count == count)
        #expect(Self.fighting(full).contains(10), "the end of the place keeps its fight")
        #expect(full.rooms.values.allSatisfy { $0.loot == "Coins" }, "only the creatures go")

        var sparse = Self.encounters(in: [4])
        AdventureFightPlan.apply(to: &sparse, rooms: Self.rooms, danger: danger, seed: 3)
        #expect(Self.fighting(sparse).count == count)
        #expect(!Self.fighting(sparse).contains(11), "nobody waits in a passage")
    }

    @Test("Without any creature nothing is made up")
    func noCreatures() {
        var result = AdventureEncounterResult()
        AdventureFightPlan.apply(to: &result, rooms: Self.rooms, danger: .deadly, seed: 1)
        #expect(Self.fighting(result).isEmpty)
    }

    @Test("A friend stands in no room, a foe of the story keeps theirs and is not copied")
    func people() {
        var result = AdventureEncounterResult(
            rooms: [
                1: .init(creatures: [.init(source: .new("Berta"), count: 1)]),
                2: .init(creatures: [.init(source: .new("Varn"), count: 1)]),
                3: .init(creatures: [.init(source: .new("Rat"), count: 2)]),
                4: .init(creatures: [.init(source: .new("Rat"), count: 2)]),
                5: .init(creatures: [.init(source: .new("Rat"), count: 2)])
            ],
            newCreatures: ["Berta": "A cook.", "Varn": "A cultist.", "Rat": "A big rat."],
            people: ["Berta": AdventurePerson(isFoe: false), "Varn": AdventurePerson(isFoe: true)]
        )
        AdventureFightPlan.apply(to: &result, rooms: Self.rooms, danger: .easy, seed: 5)

        #expect(result.rooms[1]?.creatures.isEmpty == true)
        #expect(result.rooms[2]?.creatures.map(\.source) == [.new("Varn")])
        #expect(Self.fighting(result).count == 2)
        #expect(result.newCreatures["Berta"] != nil, "the story still has them")

        var deadly = AdventureEncounterResult(
            rooms: [2: .init(creatures: [.init(source: .new("Varn"), count: 1)])],
            newCreatures: ["Varn": "A cultist."], people: ["Varn": AdventurePerson(isFoe: true)]
        )
        AdventureFightPlan.apply(to: &deadly, rooms: Self.rooms, danger: .deadly, seed: 5)
        #expect(Self.fighting(deadly) == [2], "there is only one of them")
    }

    @Test("Only a room to sleep in has sleepers, and the listening at its door says so")
    func sleepers() {
        let room = AdventureResolvedRoom(creatures: [AdventureResolvedCreature(characterId: UUID(), name: "Guard", count: 2)])
        let awake = AdventureRoomStoryAssembler.actions(for: room, written: nil, languageCode: "en")
        #expect(awake.sleep == nil)
        let asleep = AdventureRoomStoryAssembler.actions(for: room, written: nil, languageCode: "en", sleepRoll: "Stealth: hard")
        #expect(asleep.sleep?.label == "Stealth: hard")
        #expect(asleep.listen?.contains("snoring") == true)
        #expect(AdventureRoomStoryAssembler.actions(
            for: AdventureResolvedRoom(), written: nil, languageCode: "en", sleepRoll: "Stealth: hard"
        ).sleep == nil, "an empty room has nobody to wake")
        #expect(CoMasterRoomActions(content: asleep.lines.joined(separator: "\n")) == asleep)
    }
}
#endif
