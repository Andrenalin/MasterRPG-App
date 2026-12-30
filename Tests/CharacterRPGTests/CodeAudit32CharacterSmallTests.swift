// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

@MainActor
@Suite("Code audit 32, small Character findings")
struct CodeAudit32CharacterSmallTests {
    @Test("A choice counted by points offers none without points, one of one swaps, one of two stops at two")
    func choiceLimits() {
        let none = CharacterChoiceLimit(count: 0, isCounted: true)
        #expect(none.remaining(level: nil, chosen: 0, spentLevels: 0) == 0)
        #expect(none.choosing("A", times: 1, from: []) == nil)
        // Taking back is always possible, also when the points are gone meanwhile.
        #expect(none.choosing("A", times: 0, from: ["A", "B"]) == ["B"])

        let one = CharacterChoiceLimit(count: 1, isCounted: true)
        #expect(one.maximum(taken: 1, copies: 3, remaining: 1) == 1)
        #expect(one.choosing("B", times: 1, from: ["A"]) == ["B"])

        let two = CharacterChoiceLimit(count: 2)
        #expect(two.remaining(level: nil, chosen: 1, spentLevels: 0) == 1)
        #expect(two.choosing("C", times: 1, from: ["A", "B"]) == nil)
    }

    @Test("A choice of one value is asked once, whatever the levels that make it")
    func adviceMergesLevels() {
        let step = RuleStep(kind: .choice, name: "Talent", options: ["Climb", "Swim"])
        // Two new ones: whatever the first choice takes, the second still has something to choose between.
        let higher = RuleStep(kind: .choice, name: "talent", options: ["Swim", "Ride", "Jump"])
        var run = CharacterRuleRun(actions: [CharacterRuleAction(step), CharacterRuleAction(higher, level: 2)])
        var random = SystemRandomNumberGenerator()
        run.rollAll(using: &random)

        let request = CharacterAdvisor.request(for: run, ruleName: "R", concept: "")

        #expect(request.choices.map(\.name) == ["Talent"])
        #expect(request.choices.first?.options == ["Climb", "Swim", "Ride", "Jump"])
    }

    @Test("A choice that may be left open is not made a second time")
    func optionalChoiceIsMadeOnce() {
        let step = RuleStep(kind: .choice, name: "Hero Class", options: ["Paladin", "Ranger"], isOptional: true)
        var run = CharacterRuleRun(actions: [CharacterRuleAction(step)], base: ["hero class": "Paladin"])
        var random = SystemRandomNumberGenerator()
        run.rollAll(using: &random)

        #expect(run.activeSlots.first.map { run.options(of: $0) } ?? [] == [])
    }

    @Test("A spread keeps the names of one that applies at other levels only")
    func sharedNamesOfAppliedSpreadsOnly() {
        let id = UUID()
        let wide = RuleStep(kind: .spread, options: ["ST", "DX", "IQ"])
        var later = RuleStep(kind: .spread, options: ["ST"])
        later.fromLevel = 5

        let kept = CharacterRuleCleanup.withoutSharedNames([id: [wide, later]])
        #expect(kept[id]?.first?.options == ["ST", "DX", "IQ"])

        let stripped = CharacterRuleCleanup.withoutSharedNames([id: [wide, RuleStep(kind: .spread, options: ["ST"])]])
        #expect(stripped[id]?.first?.options == ["DX", "IQ"])
    }

    @Test("Empty and repeated option names are no options")
    func optionNames() {
        let step = RuleStep(kind: .choice, name: "Race", options: ["Elf", "", "Elf", "  ", "Orc"])
        let rule = CharacterCreationRule(
            id: UUID(), name: "R", steps: [CharacterCreationRule.Step(id: UUID(), title: "S", text: "", step: step)]
        )

        #expect(CharacterRuleAction.actions(of: rule).first?.step.options == ["Elf", "Orc"])
    }
}

#endif
