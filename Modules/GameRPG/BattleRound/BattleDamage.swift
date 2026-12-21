// @copyright André Trettin

import CoreRPG
import Foundation
import MapRPG

/// The damage a player reports for a foe: what is left of its hit points, and whether it falls. Pure, so the arithmetic is tested
/// without a game.
enum BattleDamage {
    struct Result: Equatable {
        var remaining: Int
        var isDown: Bool
    }

    /// `nil` for no damage (zero or less): nothing to apply.
    static func result(hitPoints: Int, damage: Int) -> Result? {
        guard damage > 0 else { return nil }
        let remaining = SheetNumberLimit.sum(hitPoints, -damage)
        return Result(remaining: remaining, isDown: remaining <= 0)
    }
}

extension BattleRoundController {
    /// Takes `damage` off the combatant's hit points. A foe (not a player pin) at zero hit points or less is marked dead. A
    /// combatant without a Hit Points value takes none: mark it dead by hand.
    @discardableResult
    func applyDamage(_ combatantId: UUID, _ damage: Int) -> Bool {
        guard let combatant = model.combatant(id: combatantId),
              let current = hitPoints(for: combatant),
              let result = BattleDamage.result(hitPoints: current, damage: damage),
              setHitPoints(combatantId, result.remaining) else { return false }
        if result.isDown, !combatant.isPlayer { _ = setDead(combatantId, true) }
        return true
    }
}
