// @copyright André Trettin

#if canImport(Testing)
import Foundation
import MapRPG
import Testing

@testable import GameRPG

/// CODE_AUDIT_32 §8.10: a foe's damage field does not depend on its hit point row being open.
@MainActor
@Suite("Code audit 32 interface: battle")
struct CodeAudit32BattleInterfaceTests {
    private func combatant(isPlayer: Bool) -> BattleCombatant {
        BattleCombatant(pin: MapPinModel(id: UUID(), name: "Goblin", isPlayer: isPlayer), sourceCharacterId: nil, gameCharacterId: nil)
    }

    @Test("A foe always offers the damage field, a player's Character with its hit point row")
    func damageField() {
        #expect(combatant(isPlayer: false).offersDamageField(withHitPointRow: false))
        #expect(!combatant(isPlayer: true).offersDamageField(withHitPointRow: false))
        #expect(combatant(isPlayer: true).offersDamageField(withHitPointRow: true))
    }
}
#endif
