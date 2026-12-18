// @copyright André Trettin

import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import CharacterRPG
@testable import MapRPG

@MainActor
@Suite("Pin height refresh")
struct PinHeightRefreshTests {
    /// A game with one map and the given pins; each character is `(id, entry name, entry value)`.
    private func makeGame(
        pins: [MapPinModel],
        characters: [(id: UUID, entryName: String, value: String)] = []
    ) async throws -> (sut: MapRPG.GameController, mapId: UUID) {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        for character in characters {
            let entry = ValueEntryModel(id: UUID(), name: character.entryName, type: .text, value: character.value)
            root.characterRoot.itemController.replace(
                model: ValueModel(id: character.id, name: "Monster", entries: [entry]),
                isInsert: true
            )
        }
        let mapId = UUID()
        let map = MapModel(id: mapId, name: "Dungeon", mapPins: pins)
        root.itemController.replace(model: map, isInsert: true)
        root.gameController.setGame(item: map.copy(), itemId: mapId)
        return (root.gameController, mapId)
    }

    private func pin(_ sut: MapRPG.GameController, _ mapId: UUID, _ id: UUID) throws -> MapPinModel {
        try #require(sut.gameItem(for: mapId).mapPins.first { $0.id == id })
    }

    @Test("A range entry rolls once: the height lies in the range and stays across syncs")
    func rangeEntryRollsOnce() async throws {
        let characterId = UUID()
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(
            pins: [MapPinModel(id: pinId, name: "Wolf", characterId: characterId, size: .normal)],
            characters: [(characterId, "Body Height", "155-210")]
        )

        #expect(sut.refreshPinHeights(for: mapId))
        let first = try pin(sut, mapId, pinId)
        let roll = try #require(first.heightRoll)
        let scale = try #require(first.heightScale)
        let meters = 1.55 + (2.10 - 1.55) * roll
        #expect(first.isHeightFixed)
        #expect(abs(scale - meters / PinHeightScale.referenceHeight) < 1e-9)

        // A second sync changes nothing, so nothing is broadcast and the height does not move.
        #expect(!sut.refreshPinHeights(for: mapId))
        #expect(try pin(sut, mapId, pinId).heightRoll == roll)
        #expect(try pin(sut, mapId, pinId).heightScale == scale)
    }

    @Test("A size category entry fixes the height inside that category's range")
    func categoryEntry() async throws {
        let characterId = UUID()
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(
            pins: [MapPinModel(id: pinId, name: "Ogre", characterId: characterId, size: .normal)],
            characters: [(characterId, "Size", "Huge")]
        )

        sut.refreshPinHeights(for: mapId)

        let refreshed = try pin(sut, mapId, pinId)
        let roll = try #require(refreshed.heightRoll)
        let range = PinHeightRange.range(for: .huge)
        let expected = PinHeightScale.scale(heightMeters: PinHeightRange.meters(in: range, roll: roll), size: .normal)
        #expect(refreshed.isHeightFixed)
        #expect(refreshed.heightScale == expected)
    }

    @Test("A pin without character rolls in its own category and keeps the size changer")
    func pinWithoutCharacter() async throws {
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(pins: [MapPinModel(id: pinId, name: "Goblin", size: .small)])

        #expect(sut.refreshPinHeights(for: mapId))

        let refreshed = try pin(sut, mapId, pinId)
        let roll = try #require(refreshed.heightRoll)
        let meters = PinHeightRange.meters(in: PinHeightRange.range(for: .small), roll: roll)
        #expect(!refreshed.isHeightFixed)
        #expect(refreshed.heightScale == PinHeightScale.scale(heightMeters: meters, size: .small))
    }

    @Test("A character without a Height entry is treated like no character")
    func characterWithoutHeight() async throws {
        let characterId = UUID()
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(
            pins: [MapPinModel(id: pinId, name: "Goblin", characterId: characterId, size: .small)],
            characters: [(characterId, "Hit Points", "7")]
        )

        sut.refreshPinHeights(for: mapId)

        let refreshed = try pin(sut, mapId, pinId)
        #expect(refreshed.heightScale != nil)
        #expect(!refreshed.isHeightFixed)
    }

    @Test("The size changer moves to the next category and rolls the height again")
    func resizeRollsAgain() async throws {
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(pins: [MapPinModel(id: pinId, name: "Goblin", size: .normal, timeInterval: 1)])
        sut.refreshPinHeights(for: mapId)
        // A roll that no random roll can repeat.
        _ = sut.updatePinState(itemId: mapId, pinId: pinId) { $0.heightRoll = 2 }

        #expect(sut.resizePin(itemId: mapId, pinId: pinId))

        let resized = try pin(sut, mapId, pinId)
        #expect(resized.size == .large)
        #expect(resized.heightRoll != 2)
        #expect(try #require(resized.heightRoll) <= 1)
    }

    @Test("The size changer is refused for a pin whose character's entry decides the height")
    func resizeRefusedForFixedHeight() async throws {
        let characterId = UUID()
        let pinId = UUID()
        let (sut, mapId) = try await makeGame(
            pins: [MapPinModel(id: pinId, name: "Wolf", characterId: characterId, size: .normal, timeInterval: 1)],
            characters: [(characterId, "Height", "155-210")]
        )

        #expect(!sut.resizePin(itemId: mapId, pinId: pinId))

        let unchanged = try pin(sut, mapId, pinId)
        #expect(unchanged.size == .normal)
        #expect(unchanged.isHeightFixed)
    }

    @Test("The action menu switches the resize button off for a fixed height only")
    func resizeButtonDisabled() {
        var pin = MapPinModel(id: UUID(), name: "Wolf")
        #expect(MapPinButtonType.resize.isEnabled(for: pin))

        pin.isHeightFixed = true
        #expect(!MapPinButtonType.resize.isEnabled(for: pin))
        #expect(MapPinButtonType.dead.isEnabled(for: pin))
    }
}
