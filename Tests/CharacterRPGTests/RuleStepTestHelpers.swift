// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation

@testable import CharacterRPG

/// Steps written as the short lines Rules once held them in: less to read than their values.
func ruleSteps(_ lines: [String]) -> [RuleStep] {
    lines.compactMap { RuleStepLines.step(line: $0) }
}

func ruleActions(_ lines: [String]) -> [CharacterRuleAction] {
    ruleSteps(lines).map { CharacterRuleAction($0) }
}

/// A Rule with one entry for each line.
func creationRule(_ lines: [String], name: String = "Creation") -> CharacterCreationRule {
    CharacterCreationRule(id: UUID(), name: name, steps: ruleSteps(lines).map {
        CharacterCreationRule.Step(id: UUID(), title: $0.name, text: "", step: $0)
    })
}

/// Rules held in memory, written as the Rule module would.
final class TestRuleProvider: CharacterCreationRuleProviding {
    init(rule: CharacterCreationRule) {
        self.rule = rule
    }

    var rule: CharacterCreationRule

    func creationRules() -> [CharacterCreationRuleChoice] { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] }
    func creationRule(_ ruleId: UUID) -> CharacterCreationRule? { ruleId == rule.id ? rule : nil }

    func saveSteps(_ steps: [CharacterCreationRule.Step], ruleId: UUID) {
        rule.steps = steps
    }
}

extension CharacterGeneratorSteps {
    /// The steps without a model: a run on screen asks one on its own, and Private Cloud Compute ends a test process.
    var withoutModel: CharacterGeneratorSteps {
        var steps = self
        steps.availableModels = { [] }
        return steps
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

#endif
