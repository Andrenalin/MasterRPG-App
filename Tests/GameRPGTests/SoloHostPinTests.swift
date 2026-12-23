// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import GameRPG

/// The host of a Solo Game gets a pin like every other player.
@MainActor
@Suite("Solo Game host pin")
struct SoloHostPinTests {
    @Test("The host's Character is added to the party and gets a pin")
    func hostIsAdded() {
        let host = UUID()
        let other = TablePlayerModel(characterId: UUID())

        let added = GameRoot.addingHost(characterId: host, to: [other])

        #expect(added.tablePlayers.map(\.characterId) == [other.characterId, host])
        #expect(added.hostId == added.tablePlayers.last?.id)
        let pins = TablePlayerResolver.pinPlayers(roster: [], tablePlayers: added.tablePlayers) { _ in "Name" }
        #expect(pins.contains { $0.characterId == host })
    }

    @Test("A host Character the Adventure has already is switched on, not added twice")
    func hostAlreadyThere() {
        let host = UUID()
        let stored = TablePlayerModel(characterId: host, isEnabled: false)

        let added = GameRoot.addingHost(characterId: host, to: [stored])

        #expect(added.tablePlayers.count == 1)
        #expect(added.tablePlayers.first?.isEnabled == true)
        #expect(added.hostId == nil)
    }
}
#endif
