// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// CODE_AUDIT_32 §6: numbers of a package or a synced row are bounded before anything counts with them.
@MainActor
@Suite("Code audit 32 security: Character")
struct CodeAudit32CharacterSecurityTests {
    @Test("A level outside the range is read as the nearest bound", arguments: [
        (Int.min, 1), (0, 1), (7, 7), (Int.max, ValueModel.levelRange.upperBound),
    ])
    func level(stored: Int, read: Int) throws {
        let character = ValueModel(id: UUID(), name: "Elf", level: stored)
        #expect(character.level == read)

        let decoded = try JSONDecoder().decode(ValueModel.self, from: JSONEncoder().encode(character))
        #expect(decoded.level == read)
    }

    @Test("The numbers of a decoded step and its parts are bounded")
    func stepNumbers() throws {
        var step = RuleStep(kind: .spread, options: ["Body"])
        step.amount = .max
        step.minimum = .max
        step.maximum = .max
        step.count = .max
        step.fromLevel = .min
        var cost = RuleStepCost(name: "Body", cost: 1)
        cost.cost = .max
        cost.maximum = .min
        step.costs = [cost]
        var requirement = RuleStepRequirement(name: "", value: "")
        requirement.rank = .max
        step.requirements = [requirement]

        let decoded = try JSONDecoder().decode(RuleStep.self, from: JSONEncoder().encode(step))

        let bound = RuleStepLines.largestNumber
        #expect(decoded.amount == bound)
        #expect(decoded.minimum == bound)
        #expect(decoded.maximum == bound)
        #expect(decoded.count == bound)
        #expect(decoded.fromLevel == -bound)
        #expect(decoded.costs == [RuleStepCost(name: "Body", cost: bound, maximum: -bound)])
        #expect(decoded.requirements.map(\.rank) == [bound])
    }

    @Test("A bonus row with an absurd amount is not read as a bonus")
    func bonusRows() {
        let rows = [(name: "Elf", content: "Bonus: Body +9223372036854775807"), (name: "Dwarf", content: "Bonus: Mind +1")]
        #expect(RuleBonusRow.rows(of: rows) == nil)
    }
}
#endif
