// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// Point pools, "take", level-up, advice and the step editor's lines.
@MainActor
@Suite("Character rules engine")
struct CharacterRulesEngineTests {
    private static let attributesLink = "[Attributes](RPG://TABLES/0/11111111-2222-3333-4444-555555555555)"
    private static let kitLink = "[Kit](RPG://TABLES/0/66666666-2222-3333-4444-555555555555)"

    private static let attributes = [
        CharacterRuleRun.Row(value: "Body", name: "Body", limits: 4...8),
        CharacterRuleRun.Row(value: "Agility", name: "Agility", limits: 4...8),
        CharacterRuleRun.Row(value: "Mind", name: "Mind", limits: 4...8)
    ]

    private static let tables = [
        attributesLink: attributes,
        kitLink: [CharacterRuleRun.Row(value: "Sword"), CharacterRuleRun.Row(value: "Rope")]
    ]

    private func actions(_ lines: [String]) -> [CharacterRuleAction] {
        lines.compactMap { CharacterRuleAction(line: $0) }
    }

    @Test("Pool and take lines are read and written back")
    func newLines() {
        let lines = ["⚙ spread 20 on \(Self.attributesLink)", "⚙ take Equipment from \(Self.kitLink) if Class = Warrior"]

        let read = actions(lines)

        #expect(read.map(\.line) == lines)
        #expect(read.first?.kind == .pool(total: 20, table: Self.attributesLink))
    }

    @Test("A point pool stays within the limits of its rows and spends all points", arguments: 1...20)
    func pool(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        var run = CharacterRuleRun(actions: actions(["⚙ spread 20 on \(Self.attributesLink)"]), tables: Self.tables)

        run.rollAll(using: &generator)

        let values = run.values
        let numbers = ["body", "agility", "mind"].compactMap { values[$0].flatMap { Int($0) } }
        #expect(numbers.count == 3)
        #expect(numbers.reduce(0, +) == 20)
        #expect(numbers.allSatisfy { (4...8).contains($0) })
    }

    @Test("A level adds points up to the maximum and gives something new", arguments: 1...10)
    func levelUp(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        let all = CharacterRuleRun.actions(
            creation: actions(["⚙ spread 20 on \(Self.attributesLink)", "⚙ choose Talent from Aim; Block; Climb", "⚙ set Level = 1"]),
            levelUp: actions(["⚙ spread 1 on \(Self.attributesLink)", "⚙ choose Talent from Aim; Block; Climb"]),
            level: 3
        )
        var run = CharacterRuleRun(actions: all, tables: Self.tables)

        run.rollAll(using: &generator)

        let values = run.values
        let numbers = ["body", "agility", "mind"].compactMap { values[$0].flatMap { Int($0) } }
        #expect(numbers.reduce(0, +) == 22)
        #expect(numbers.allSatisfy { $0 <= 8 })
        let talents = values["talent"]?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        #expect(Set(talents) == ["Aim", "Block", "Climb"])
        #expect(values["level"] == "3")
    }

    @Test("Take adds every row of the Table to the value")
    func take() {
        var generator = SeededGenerator(seed: 1)
        var run = CharacterRuleRun(actions: actions(["⚙ take Equipment from \(Self.kitLink)"]), tables: Self.tables)

        run.rollAll(using: &generator)

        #expect(run.values["equipment"] == "Sword, Rope")
        #expect(run.slots.isEmpty)
    }

    @Test("Advice picks what the rules offer and spreads the points by importance")
    func advice() {
        var generator = SeededGenerator(seed: 3)
        var run = CharacterRuleRun(
            actions: actions(["⚙ choose Class from Warrior; Wizard", "⚙ spread 20 on \(Self.attributesLink)"]), tables: Self.tables
        )
        run.rollAll(using: &generator)
        let advice = CharacterAdvice(
            weights: ["mind": 10, "body": 1, "agility": 1], choices: ["class": ["wizard", "Paladin"]]
        )

        run.apply(advice, using: &generator)

        #expect(run.values["class"] == "Wizard")
        #expect(run.values["mind"] == "8")
        let numbers = ["body", "agility", "mind"].compactMap { run.values[$0].flatMap { Int($0) } }
        #expect(numbers.reduce(0, +) == 20)
    }

    @Test("A locked choice is not changed by advice")
    func adviceKeepsLocks() {
        var generator = SeededGenerator(seed: 3)
        var run = CharacterRuleRun(actions: actions(["⚙ choose Class from Warrior; Wizard"]))
        run.rollAll(using: &generator)
        run.change(0, to: .choice(["Warrior"]), using: &generator)

        run.apply(CharacterAdvice(choices: ["class": ["Wizard"]]), using: &generator)

        #expect(run.values["class"] == "Warrior")
    }

    @Test("The limits of a pool row are read from its text")
    func rowLimits() {
        let table = CharacterRuleTable(
            link: Self.attributesLink, name: "Attributes", rows: [("Body", "Strength and health, 4–8"), ("Luck", "as rolled")]
        )

        let rows = CharacterGeneratorModel.rows(of: table)

        #expect(rows.map(\.limits) == [4...8, nil])
    }

    @Test("The step editor writes its line into the step and keeps the others")
    func stepEditor() throws {
        let step = CharacterCreationRule.Step(id: UUID(), title: "Attributes", text: "Spread your points.\n⚙ oops")
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [step])
        var saved: [UUID: [String]] = [:]
        let table = CharacterRuleTableChoice(id: UUID(), name: "Attributes")
        let model = CharacterRuleStepEditorModel(ruleId: rule.id, rule: { _ in rule }, tables: [table]) { lines, _ in saved = lines }

        model.startAdding(to: step.id)
        #expect(model.draftLine != nil || model.draft.name.isEmpty)
        model.draft.kind = .pool
        model.draft.amount = 20
        model.addDraft()

        let lines = try #require(saved[step.id])
        #expect(lines.count == 2)
        #expect(lines.first == "⚙ oops")
        #expect(CharacterRuleAction(line: lines[1])?.kind == .pool(
            total: 20, table: LinkBuilder.markdown(name: "Attributes", module: .table, itemId: table.id)
        ))
        #expect(model.steps.first?.words == "Spread your points.")
    }

    @Test("A draft with something missing is no line")
    func incompleteDraft() {
        var draft = CharacterRuleLineDraft(kind: .choose, name: "Class")
        #expect(draft.line(table: nil) == nil)
        draft.list = "Warrior, Wizard"
        #expect(draft.line(table: nil) == "⚙ choose Class from Warrior; Wizard")
        draft.conditionName = "Race"
        draft.conditionValue = "Elf"
        #expect(draft.line(table: nil) == "⚙ choose Class from Warrior; Wizard if Race = Elf")
    }

    private func steps(
        rule: CharacterCreationRule, created: @escaping @MainActor (CharacterGeneratorResult) -> Void,
        advise: @escaping @MainActor (CharacterAdvisor.Request) throws -> CharacterAdvice
    ) -> CharacterGeneratorSteps {
        CharacterGeneratorSteps(
            rules: { [] }, rule: { _ in rule }, tables: { _ in [] },
            write: { _, _, _ in CharacterRuleReading(actions: [:]) }, saveActions: { _, _ in }, blueprint: { _ in nil },
            create: { result in
                created(result)
                return UUID()
            },
            advise: { request, _ in try advise(request) }
        )
    }

    @Test("A person of a story is made from the Rules, fitted by the model, at the level asked for")
    func headlessGeneration() async throws {
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [
            .init(id: UUID(), title: "Class", text: "⚙ choose Class from Warrior; Wizard")
        ])
        var results: [CharacterGeneratorResult] = []
        var requests: [CharacterAdvisor.Request] = []
        let steps = steps(rule: rule, created: { results.append($0) }) { request in
            requests.append(request)
            return CharacterAdvice(choices: ["class": ["Wizard"]], description: "Old and wise.")
        }

        let id = try await CharacterRootModel.generateCharacter(
            steps: steps, ruleId: rule.id, levelUpRuleId: nil, level: 4, name: "Mira", concept: "a hermit", model: .onDevice
        )

        #expect(id != nil)
        #expect(requests.first?.concept == "a hermit")
        let result = try #require(results.first)
        #expect(result.name == "Mira")
        #expect(result.values["class"] == "Wizard")
        #expect(result.values["level"] == "4")
        #expect(result.description == "Old and wise.")
    }

    @Test("When the model fails, the dice of the Rules decide")
    func headlessWithoutModel() async throws {
        struct Failed: Error {}
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [
            .init(id: UUID(), title: "Class", text: "⚙ choose Class from Warrior")
        ])
        var results: [CharacterGeneratorResult] = []
        let steps = steps(rule: rule, created: { results.append($0) }) { _ in throw Failed() }

        _ = try await CharacterRootModel.generateCharacter(
            steps: steps, ruleId: rule.id, levelUpRuleId: nil, level: 1, name: "Bo", concept: "", model: .onDevice
        )

        #expect(results.first?.values["class"] == "Warrior")
    }
}

private struct SeededGenerator: RandomNumberGenerator {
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
