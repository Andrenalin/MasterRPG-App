// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
@testable import MapRPG

/// A Solo Game limits the creatures of a room, not of each kind in it.
@MainActor
@Suite("Adventure generator: creature limit")
struct AdventureCreatureLimitTests {
    @Test("Several kinds of creature share the limit of their room")
    func sharedLimit() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        var coMaster = CoMasterSettings()
        coMaster.party.players = 1
        settings.coMaster = coMaster
        var writers = AdventureGeneratorTests.writers()
        writers.encounters = { request in
            guard let room = request.rooms.first(where: { !$0.isPassage }) else { return AdventureEncounterResult() }
            let names = ["Cave rat", "Cave bat", "Cave worm"]
            return AdventureEncounterResult(
                rooms: [room.number: .init(creatures: names.map { .init(source: .new($0), count: 8) })],
                newCreatures: Dictionary(uniqueKeysWithValues: names.map { ($0, "A beast.") })
            )
        }

        let id = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(count: 1), settings: settings, writers: writers
        ) { _ in }.adventureId

        let tree = try #require(root.coMasterTree(for: id))
        let mapIds = tree.allNodes.flatMap(\.mapIds)
        let maps = Set(mapIds).compactMap { root.mapRoot.itemControllable.itemSync(for: $0) as? MapModel }
        let perRoom = maps.flatMap { map in
            map.entries.filter(\.isRoom).map { MapDoorRules.livingCreatures(in: $0, pins: map.mapPins).count }
        }
        #expect(perRoom.contains { $0 > 0 })
        #expect(perRoom.allSatisfy { $0 <= settings.creatureLimit })
    }
}
#endif
