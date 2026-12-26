// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import RuleRPG

/// A Rule's version decides whether players get it again, so it has a value written down: change it only on purpose.
@Suite("Golden Rule version value")
struct GoldenRuleVersionTests {
    @Test("The version of a Rule is the same in every build")
    @MainActor
    func version() {
        let rule = RuleModel.empty(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
        rule.name = "Climbing"
        rule.description = "Roll under Agility."

        #expect(rule.version == -2_153_811_407_379_230_242)
    }
}
