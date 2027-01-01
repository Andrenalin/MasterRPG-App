// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// Point pools, "take", level-up, advice and the step editor.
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

    @Test("Pool and take lines of older Rules are read")
    func olderLines() {
        let lines = ["⚙ spread 20 on \(Self.attributesLink)", "⚙ take Equipment from \(Self.kitLink) if Class = Warrior"]

        let read = ruleSteps(lines)

        #expect(read.first == RuleStep(kind: .pool, tables: [RuleStepTable(link: Self.attributesLink)], amount: 20))
        #expect(read.last == RuleStep(
            kind: .take, name: "Equipment", tables: [RuleStepTable(link: Self.kitLink)],
            conditions: [RuleStepCondition(name: "Class", value: "Warrior")]
        ))
    }

    @Test("A point pool stays within the limits of its rows and spends all points", arguments: 1...20)
    func pool(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        var run = CharacterRuleRun(actions: ruleActions(["⚙ spread 20 on \(Self.attributesLink)"]), tables: Self.tables)

        run.rollAll(using: &generator)

        let values = run.values
        let numbers = ["body", "agility", "mind"].compactMap { values[$0].flatMap { Int($0) } }
        #expect(numbers.count == 3)
        #expect(numbers.reduce(0, +) == 20)
        #expect(numbers.allSatisfy { (4...8).contains($0) })
    }

    @Test("A point pool replaces the blueprint's value and does not add to it", arguments: 1...10)
    func poolOverBlueprint(seed: Int) {
        let blueprintLink = "[Blueprint](RPG://VALUES/0/22222222-2222-3333-4444-555555555555)"
        let creation = creationRule(["⚙ spread 20 on \(Self.attributesLink)"])
        var rule = creation
        rule.steps.append(CharacterCreationRule.Step(
            id: UUID(), title: "Blueprint", text: "", step: RuleStep(kind: .blueprint, expression: blueprintLink)
        ))
        var sheet = CharacterRuleSheet(actions: [])
        sheet.fields = [CharacterRuleSheet.Field(name: "Body", type: .number, start: "8")]
        var composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: nil, level: 1,
            tables: [CharacterRuleTable(
                link: Self.attributesLink, name: "Attributes", rows: [("Body", "4-8"), ("Agility", "4-8"), ("Mind", "4-8")]
            )],
            blueprint: { _ in sheet }
        )
        var generator = SeededGenerator(seed: UInt64(seed))

        composed.run.rollAll(using: &generator)

        let numbers = ["body", "agility", "mind"].compactMap { composed.run.values[$0].flatMap { Int($0) } }
        #expect(numbers.reduce(0, +) == 20, "\(composed.run.values)")
    }

    @Test("A level adds points up to the maximum and gives something new", arguments: 1...10)
    func levelUp(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        let all = CharacterRuleRun.actions(
            creation: ruleActions(["⚙ spread 20 on \(Self.attributesLink)", "⚙ choose Talent from Aim; Block; Climb", "⚙ set Level = 1"]),
            levelUp: ruleActions(["⚙ spread 1 on \(Self.attributesLink)", "⚙ choose Talent from Aim; Block; Climb"]),
            level: 3
        )
        var run = CharacterRuleRun(actions: all, tables: Self.tables)

        run.rollAll(using: &generator)

        let values = run.values
        let numbers = ["body", "agility", "mind"].compactMap { values[$0].flatMap { Int($0) } }
        #expect(numbers.reduce(0, +) == 22)
        #expect(numbers.allSatisfy { $0 <= 8 })
        #expect(Set(CharacterRuleRun.parts(values["talent"])) == ["Aim", "Block", "Climb"])
        #expect(values["level"] == "3")
    }

    @Test("Take adds every row of the Table to the value")
    func take() {
        var generator = SeededGenerator(seed: 1)
        var run = CharacterRuleRun(actions: ruleActions(["⚙ take Equipment from \(Self.kitLink)"]), tables: Self.tables)

        run.rollAll(using: &generator)

        #expect(run.values["equipment"] == "Sword, Rope")
        #expect(run.slots.isEmpty)
    }

    @Test("Advice picks what the rules offer and spreads the points by importance")
    func advice() {
        var generator = SeededGenerator(seed: 3)
        var run = CharacterRuleRun(
            actions: ruleActions(["⚙ choose Class from Warrior; Wizard", "⚙ spread 20 on \(Self.attributesLink)"]), tables: Self.tables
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
        var run = CharacterRuleRun(actions: ruleActions(["⚙ choose Class from Warrior; Wizard"]))
        run.rollAll(using: &generator)
        run.change("0", to: .choice(["Warrior"]), using: &generator)

        run.apply(CharacterAdvice(choices: ["class": ["Wizard"]]), using: &generator)

        #expect(run.values["class"] == "Warrior")
    }

    @Test("The limits of a pool row are read from its text")
    func rowLimits() {
        let table = CharacterRuleTable(
            link: Self.attributesLink, name: "Attributes", rows: [("Body", "Strength and health, 4–8"), ("Luck", "as rolled")]
        )

        let rows = CharacterRuleRun.rows(of: table)

        #expect(rows.map(\.limits) == [4...8, nil])
    }

    @Test("Rows say who may take them; where nearly all do, one that does not is offered to nobody")
    func classesOfRows() {
        let link = "[Talents](RPG://TABLES/0/11111111-2222-3333-4444-555555555555)"
        let table = CharacterRuleTable(link: link, name: "Talents", rows: [
            ("Aim", "KRI 1 (III)"), ("Block", "KRI 1 (V), ZAW 4 (III) The character learns to block."),
            ("Climb", "ZAW 1 (III)"), ("Dodge", "KRI 1 (III)"), ("Lost", "text whose first line was lost"),
        ])
        var generator = SeededGenerator(seed: 2)
        var run = CharacterRuleRun(
            actions: ruleActions(["⚙ choose Class from Krieger", "⚙ choose Talent from x; y"]).prefix(1)
                + [CharacterRuleAction(RuleStep(
                    kind: .choice, name: "Talent", tables: [RuleStepTable(link: link)],
                    conditions: [RuleStepCondition(name: "Class", value: "Krieger")]
                ))],
            tables: [link: CharacterRuleRun.rows(of: table)]
        )

        run.rollAll(using: &generator)

        #expect(run.options(of: run.slots[1]) == ["Aim", "Block", "Dodge"])
    }

    @Test("Every entry a step takes gets its sub-steps, with its name in the place of {entry}")
    func subSteps() {
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [
            .init(id: Self.parentId, title: "Spells", text: "",
                  step: RuleStep(kind: .choice, name: "Spell", options: ["Light", "Spark"], count: 2)),
            .init(id: UUID(), title: "Casting", text: "",
                  step: RuleStep(kind: .formula, name: "{entry}", expression: "Mind + 1"), parentId: Self.parentId),
            .init(id: UUID(), title: "Spark burns", text: "",
                  step: RuleStep(kind: .set, name: "Burn", expression: "1",
                                 conditions: [RuleStepCondition(name: "entry", value: "Spark")]), parentId: Self.parentId),
        ])
        var generator = SeededGenerator(seed: 4)
        var run = CharacterRuleRun(actions: CharacterRuleAction.actions(of: rule))

        run.rollAll(using: &generator)

        let sheet = CharacterRuleSheet(items: run.items)
        #expect(Set(sheet.fields.filter(\.isPerEntry).map(\.name)) == ["Light", "Spark", "Burn"])
        #expect(run.values["burn"] == "1")

        run.change(run.slots[0].id, to: .choice(["Light"]), using: &generator)
        #expect(run.values["burn"] == nil)
        #expect(CharacterRuleSheet(items: run.items).fields.map(\.name).contains("Spark") == false)
    }

    private static let parentId = UUID()

    @Test("The step editor writes every change into the Rule, with sub-steps under their step")
    func stepEditor() throws {
        let step = CharacterCreationRule.Step(id: UUID(), title: "Attributes", text: "Spread your points.")
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [step])
        var saved: [CharacterCreationRule.Step] = []
        let model = CharacterRuleStepEditorModel(ruleId: rule.id, rule: { _ in rule }, tables: []) { steps, _ in saved = steps }

        var changed = step
        changed.step = RuleStep(kind: .take, name: "Kit", tables: [RuleStepTable(link: Self.kitLink)])
        model.update(changed)
        #expect(saved == [changed])

        let sub = model.add(to: step.id)
        let after = model.add()
        #expect(model.rows.map(\.depth) == [0, 1, 0])
        #expect(model.rows.map(\.id) == [step.id, sub, after])
        #expect(model.subSteps(of: step.id).map(\.id) == [sub])

        model.move(after, by: -1)
        #expect(model.rows.map(\.id) == [after, step.id, sub])

        model.remove(step.id)
        #expect(saved.map(\.id) == [after])
    }

    @Test("A dragged step takes its sub-steps with it, and stays under its step where it can")
    func stepDrag() {
        let group = CharacterCreationRule.Step(id: UUID(), title: "Group", text: "")
        let one = CharacterCreationRule.Step(id: UUID(), title: "One", text: "", parentId: group.id)
        let two = CharacterCreationRule.Step(id: UUID(), title: "Two", text: "", parentId: group.id)
        let last = CharacterCreationRule.Step(id: UUID(), title: "Last", text: "")
        let rule = CharacterCreationRule(id: UUID(), name: "Creation", steps: [group, one, two, last])
        var saved: [CharacterCreationRule.Step] = []
        let model = CharacterRuleStepEditorModel(ruleId: rule.id, rule: { _ in rule }, tables: []) { steps, _ in saved = steps }
        func titles() -> [String] { model.rows.map { "\($0.depth) \($0.step.title)" } }

        // After the other sub-step, and still before "Last".
        model.move(fromOffsets: [1], toOffset: 3)
        #expect(titles() == ["0 Group", "1 Two", "1 One", "0 Last"])
        #expect(saved.map(\.title) == ["Group", "Two", "One", "Last"])

        // The group with its sub-steps, to the end.
        model.move(fromOffsets: [0], toOffset: 4)
        #expect(titles() == ["0 Last", "0 Group", "1 Two", "1 One"])

        // Between sub-steps it goes under their step.
        model.move(fromOffsets: [0], toOffset: 3)
        #expect(titles() == ["0 Group", "1 Two", "1 Last", "1 One"])

        // Before a step of the top level it leaves.
        model.move(fromOffsets: [2], toOffset: 0)
        #expect(titles() == ["0 Last", "0 Group", "1 Two", "1 One"])

        // Into itself: nothing moves.
        model.move(fromOffsets: [1], toOffset: 3)
        #expect(titles() == ["0 Last", "0 Group", "1 Two", "1 One"])
    }

    private func steps(
        rule: CharacterCreationRule, created: @escaping @MainActor (CharacterGeneratorResult) -> Void,
        advise: @escaping @MainActor (CharacterAdvisor.Request) throws -> CharacterAdvice
    ) -> CharacterGeneratorSteps {
        CharacterGeneratorSteps(
            rules: { [] }, rule: { _ in rule }, tables: { _ in [] },
            write: { _, _, _, _ in CharacterRuleReading(steps: [:]) }, saveSteps: { _, _ in }, blueprint: { _ in nil },
            create: { result in
                created(result)
                return UUID()
            },
            advise: { request, _ in try advise(request) },
            tell: { _, _ in CharacterStory() }
        )
    }

    @Test("A person of a story is made from the Rules, fitted by the model, at the level asked for")
    func headlessGeneration() async throws {
        let rule = creationRule(["⚙ choose Class from Warrior; Wizard"])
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
        #expect(result.level == 4)
        #expect(result.description == "Old and wise.")
    }

    @Test("When the model fails, the dice of the Rules decide")
    func headlessWithoutModel() async throws {
        struct Failed: Error {}
        let rule = creationRule(["⚙ choose Class from Warrior"])
        var results: [CharacterGeneratorResult] = []
        let steps = steps(rule: rule, created: { results.append($0) }) { _ in throw Failed() }

        _ = try await CharacterRootModel.generateCharacter(
            steps: steps, ruleId: rule.id, levelUpRuleId: nil, level: 1, name: "Bo", concept: "", model: .onDevice
        )

        #expect(results.first?.values["class"] == "Warrior")
    }
}
#endif
