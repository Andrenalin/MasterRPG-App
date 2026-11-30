// @copyright André Trettin

import CoreRPG
import Testing

@testable import GameRPG
@testable import MapRPG

@MainActor
@Suite("Battle round presentation")
struct BattleRoundPresentationTests {
    @Test("Card snapshots preserve stable order and precompute participant state")
    func cardPresentations() throws {
        let model = BattleRoundPreviewData.model()

        let cards = model.cardPresentations
        let activeCard = try #require(cards.first)

        #expect(cards.map(\.rank) == Array(1...cards.count))
        #expect(activeCard.isActive)
        #expect(activeCard.defenders.count == 2)
        #expect(activeCard.attacker.rolls.map(\.total) == [17])
        #expect(activeCard.defenders.first?.rolls.map(\.total) == [9])
        #expect(activeCard.defenders.first?.isRollRecipient == true)
    }
}

@MainActor
@Suite("Battle round mark as opponent")
struct BattleRoundMarkOpponentTests {
    @Test("Only a living combatant that is neither the active attacker nor its target can be marked")
    func cardEligibility() {
        // Given: Aria has the turn, Goblin Captain and Skeleton Archer are her targets,
        // Borin is a bystander and the Fallen Cultist is dead.
        let model = BattleRoundPreviewData.model()
        let cards = Dictionary(uniqueKeysWithValues: model.cardPresentations.map { ($0.attacker.combatant.name, $0) })

        // Then
        #expect(cards["Aria Swiftwind"]?.canMarkOpponent == false)
        #expect(cards["Borin Stoneguard"]?.canMarkOpponent == true)
        #expect(cards["Goblin Captain"]?.canMarkOpponent == false)
        #expect(cards["Fallen Cultist"]?.canMarkOpponent == false)
        for card in model.cardPresentations {
            #expect(model.canMarkOpponent(card.attacker.combatant.id) == card.canMarkOpponent)
        }
    }

    @Test("Nobody can be marked while no attacker has the turn")
    func noActiveAttacker() async throws {
        let fixture = try await BattleScreenFixture.make()
        #expect(fixture.controller.model.activeAttackerId == nil)

        #expect(fixture.controller.model.cardPresentations.allSatisfy { !$0.canMarkOpponent })
        #expect(!fixture.controller.markOpponent(fixture.goblin.id))
    }

    @Test("Marking highlights the pin and makes it a target of the active attacker")
    func marksTarget() async throws {
        // Given: the hero has the turn and no targets.
        let fixture = try await BattleScreenFixture.make()
        let model = fixture.controller.model
        let hero = try #require(model.combatants.first { $0.isPlayer })
        try #require(fixture.controller.activateAttacker(hero.id))
        #expect(model.activeEntry?.defenderIds.isEmpty == true)

        // When / Then: the attacker cannot target itself.
        #expect(!fixture.controller.markOpponent(hero.id))

        // When
        #expect(fixture.controller.markOpponent(fixture.goblin.id))

        // Then
        #expect(model.activeEntry?.defenderIds == [fixture.goblin.id])
        let goblinPin = fixture.root.mapRoot.gameController.gameItem(for: fixture.mapId).mapPins
            .first { $0.id == fixture.goblin.pinId }
        #expect(goblinPin?.isHighlighted == true)
        #expect(!model.canMarkOpponent(fixture.goblin.id))
        // A second mark changes nothing and must not toggle the highlight off.
        #expect(!fixture.controller.markOpponent(fixture.goblin.id))
        #expect(model.activeEntry?.defenderIds == [fixture.goblin.id])
    }

    @Test("Removing an opponent takes it off the active attacker but keeps it in the battle")
    func removesTarget() async throws {
        // Given: the hero has the turn and the goblin as its target.
        let fixture = try await BattleScreenFixture.make()
        let model = fixture.controller.model
        let hero = try #require(model.combatants.first { $0.isPlayer })
        try #require(fixture.controller.activateAttacker(hero.id))
        try #require(fixture.controller.markOpponent(fixture.goblin.id))

        // When / Then: only a target of the active attacker can be removed.
        #expect(!fixture.controller.removeOpponent(fixture.blank.id))
        #expect(!fixture.controller.removeOpponent(hero.id))

        // When
        #expect(fixture.controller.removeOpponent(fixture.goblin.id))

        // Then
        #expect(model.activeEntry?.defenderIds.isEmpty == true)
        let goblinPin = fixture.root.mapRoot.gameController.gameItem(for: fixture.mapId).mapPins
            .first { $0.id == fixture.goblin.pinId }
        #expect(goblinPin?.isHighlighted == false)
        #expect(model.combatant(id: fixture.goblin.id) != nil)
        #expect(model.entries.contains { $0.attackerId == fixture.goblin.id })
        #expect(model.canMarkOpponent(fixture.goblin.id))
        // A second remove changes nothing and must not highlight it again.
        #expect(!fixture.controller.removeOpponent(fixture.goblin.id))
        let goblinPinAfterSecondRemove = fixture.root.mapRoot.gameController.gameItem(for: fixture.mapId).mapPins
            .first { $0.id == fixture.goblin.pinId }
        #expect(goblinPinAfterSecondRemove?.isHighlighted == false)
    }
}
