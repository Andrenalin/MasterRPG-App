// @copyright André Trettin

import Foundation
import Testing

@testable import GameRPG

/// The damage a player reports in the Battle Round.
@Suite("Battle damage")
struct BattleDamageTests {
    @Test("Damage comes off the hit points")
    func remaining() {
        #expect(BattleDamage.result(hitPoints: 12, damage: 5) == BattleDamage.Result(remaining: 7, isDown: false))
    }

    @Test("A foe at zero or below falls")
    func down() {
        #expect(BattleDamage.result(hitPoints: 5, damage: 5) == BattleDamage.Result(remaining: 0, isDown: true))
        #expect(BattleDamage.result(hitPoints: 3, damage: 10) == BattleDamage.Result(remaining: -7, isDown: true))
    }

    @Test("No damage changes nothing")
    func none() {
        #expect(BattleDamage.result(hitPoints: 5, damage: 0) == nil)
        #expect(BattleDamage.result(hitPoints: 5, damage: -3) == nil)
    }
}
