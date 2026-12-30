// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// "No AI", the model that runs on its own, its answers, the weights of the points and the blueprint.
@Suite("Character generator options")
@MainActor
struct CharacterGeneratorOptionsTests {
    private static let rule = creationRule([
        "⚙ choose Volk from Elf; Zwerg",
        "⚙ choose Klasse from Krieger; Zauberwirker",
        "⚙ choose Geschlecht from weiblich",
        "⚙ spread 12 on Stärke, Härte, Verstand, Aura (0-6)",
        "⚙ add 1 to Verstand, Aura if Klasse = Zauberwirker",
        "⚙ add 1 to Stärke, Härte if Klasse = Krieger",
    ])

    private final class Calls {
        var advised: [CharacterAdvisor.Request] = []
        var told: [CharacterStoryWriter.Request] = []
    }

    private func steps(
        rule: CharacterCreationRule = rule, calls: Calls,
        story: CharacterStory = CharacterStory(name: "Mira Thornfield", description: "She left the hills.", tags: ["quiet"]),
        created: @escaping @MainActor (CharacterGeneratorResult) -> Void = { _ in }
    ) -> CharacterGeneratorSteps {
        CharacterGeneratorSteps(
            rules: { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] }, rule: { _ in rule }, tables: { _ in [] },
            availableModels: { [.onDevice] }, write: { _, _, _, _ in CharacterRuleReading(steps: [:]) }, saveSteps: { _, _ in },
            blueprint: { _ in nil },
            create: { result in
                created(result)
                return UUID()
            },
            advise: { request, _ in
                calls.advised.append(request)
                return CharacterAdvice(choices: ["klasse": ["Zauberwirker"]])
            },
            tell: { request, _ in
                calls.told.append(request)
                return story
            }
        )
    }

    @Test("A model writes name and story when the screen opens and on Roll All; without a concept the dice choose")
    func writesOnItsOwn() async throws {
        let calls = Calls()
        var results: [CharacterGeneratorResult] = []
        let model = CharacterGeneratorModel(steps: steps(calls: calls) { results.append($0) })

        model.begin()
        await model.waitForAdvice()

        #expect(calls.advised.isEmpty)
        #expect(calls.told.count == 1)
        #expect(model.suggestedName == "Mira Thornfield")
        #expect(model.story == "She left the hills.")

        model.rollAll()
        await model.waitForAdvice()
        #expect(calls.told.count == 2)

        model.story = "Changed by hand."
        model.create()
        #expect(await awaitCondition { !results.isEmpty })
        #expect(results.first?.name == "Mira Thornfield")
        #expect(results.first?.description == "Changed by hand.")
        #expect(results.first?.tags == ["quiet"])
    }

    @Test("With a concept the model chooses, and the story is told of that choice")
    func conceptChooses() async throws {
        let calls = Calls()
        let model = CharacterGeneratorModel(steps: steps(calls: calls))
        model.begin()
        await model.waitForAdvice()

        model.concept = "a hermit"
        model.fitToConcept()
        await model.waitForAdvice()

        #expect(calls.advised.map(\.concept) == ["a hermit"])
        #expect(model.values["klasse"] == "Zauberwirker")
        #expect(calls.told.last?.traits.contains(.init(name: "Klasse", value: "Zauberwirker")) == true)

        // The points follow the class the model chose, not the one the dice had before.
        for _ in 0..<12 {
            model.rollAll()
            await model.waitForAdvice()
            let number = { (name: String) in model.values[name].flatMap { Int($0) } ?? 0 }
            #expect(min(number("verstand"), number("aura")) > max(number("stärke"), number("härte")), "\(model.values)")
        }
    }

    @Test("A choice below another one is offered with it, and picks both")
    func subChoices() throws {
        let parent = UUID()
        let rule = CharacterCreationRule(id: UUID(), name: "R", steps: [
            .init(id: parent, title: "Klasse", text: "", step: RuleStep(kind: .choice, name: "Klasse", options: ["Krieger", "Zauberwirker"])),
            .init(id: UUID(), title: "Art", text: "", step: RuleStep(
                kind: .choice, name: "Klasse", options: ["Heiler", "Zauberer"],
                conditions: [RuleStepCondition(name: "entry", value: "Zauberwirker")]
            ), parentId: parent),
        ])
        var random = SeededGenerator(seed: 1)
        var run = CharacterRuleRun(actions: CharacterRuleAction.actions(of: rule))
        run.rollAll(using: &random)

        let request = CharacterAdvisor.request(for: run, ruleName: "R", concept: "a healer")
        let advice = CharacterAdvisor.advice(from: "Klasse: Zauberwirker / Heiler", request: request)
        run.apply(advice, using: &random)

        #expect(request.choices.map(\.options) == [["Krieger", "Zauberwirker / Heiler", "Zauberwirker / Zauberer"]])
        #expect(run.values["klasse"] == "Zauberwirker, Heiler")
    }

    @Test("\"No AI\" asks no model; values are rolled within the limits and the name comes from the lists")
    func noModel() async throws {
        let calls = Calls()
        let model = CharacterGeneratorModel(steps: steps(calls: calls))
        model.begin()
        await model.waitForAdvice()

        model.writerModel = nil
        #expect(model.story.isEmpty)
        let asked = calls.told.count
        model.rollAll()
        await model.waitForAdvice()

        #expect(calls.told.count == asked)
        let first = try #require(model.suggestedName.split(separator: " ").first)
        #expect(CharacterFantasyNames.female.contains(String(first)))
        let spread = ["stärke", "härte", "verstand", "aura"].compactMap { model.values[$0].flatMap { Int($0) } }
        #expect(spread.reduce(0, +) == 13)
        #expect(spread.allSatisfy { (0...7).contains($0) })
    }

    @Test("A typed story stays on Roll All and when the model is changed")
    func typedStoryStays() async throws {
        let model = CharacterGeneratorModel(steps: steps(calls: Calls()))
        model.begin()
        await model.waitForAdvice()

        model.story = "My own words."
        model.rollAll()
        await model.waitForAdvice()
        #expect(model.story == "My own words.")

        model.writerModel = nil
        #expect(model.story == "My own words.")
    }

    @Test("The values of the chosen class get the most points", arguments: ["Krieger", "Zauberwirker"])
    func classValuesLead(characterClass: String) throws {
        var random = SeededGenerator(seed: 5)
        var run = CharacterRuleRun(actions: CharacterRuleAction.actions(of: Self.rule))
        run.rollAll(using: &random)
        let classSlot = try #require(run.activeSlots.first { run.options(of: $0).contains(characterClass) })
        run.change(classSlot.id, to: .choice([characterClass]), using: &random)
        let sheet = CharacterRuleSheet(items: run.items)

        var advice = CharacterAdvice()
        advice.weights = run.balancedWeights([:], sheet: sheet, using: &random)
        run.apply(advice, using: &random)

        let own = characterClass == "Krieger" ? ["stärke", "härte"] : ["verstand", "aura"]
        let other = characterClass == "Krieger" ? ["verstand", "aura"] : ["stärke", "härte"]
        let number = { (name: String) in run.values[name].flatMap { Int($0) } ?? 0 }
        #expect(own.map(number).min() ?? 0 > other.map(number).max() ?? 0, "\(run.values)")
    }

    @Test("A value a formula adds to a class value counts too")
    func formulaPartners() {
        let rule = creationRule([
            "⚙ choose Klasse from Zauberwirker",
            "⚙ spread 20 on Körper, Geist (4-16)",
            "⚙ spread 4 on Stärke, Aura (0-4)",
            "⚙ add 1 to Aura if Klasse = Zauberwirker",
            "⚙ formula Zaubern = Geist + Aura",
        ])
        var random = SeededGenerator(seed: 9)
        var run = CharacterRuleRun(actions: CharacterRuleAction.actions(of: rule))
        run.rollAll(using: &random)

        let scores = run.keyScores(sheet: CharacterRuleSheet(items: run.items))

        #expect(scores["aura"] == 6)
        #expect(scores["geist"] == 3)
        #expect(scores["körper"] == nil)
    }

    @Test("A model's answer is read line by line; what was not asked for is left out")
    func readsAdvice() {
        let request = CharacterAdvisor.Request(
            concept: "", ruleName: "R", level: 1,
            choices: [.init(name: "Klasse", options: ["Krieger", "Zauberwirker"]), .init(name: "Klasse", options: ["Heiler"])],
            values: ["Aura"]
        )

        let advice = CharacterAdvisor.advice(
            from: "**Klasse:** zauberwirker\n- Klasse: Heiler.\nAura: 9/10\nVolk: Zwerg\nKlasse: Paladin", request: request
        )

        #expect(advice.choices == ["klasse": ["Zauberwirker", "Heiler"]])
        #expect(advice.weights == ["aura": 9])
    }

    @Test("Name, tags and a story of several lines are read; an answer without a story is none")
    func readsStory() {
        let story = CharacterStoryWriter.story(
            from: "**Name:** Borin Eisenfaust\nTags: mürrisch, treu , Brücke\nStory: Borin wacht.\n\nEr schweigt."
        )

        #expect(story == CharacterStory(name: "Borin Eisenfaust", description: "Borin wacht.\n\nEr schweigt.", tags: ["mürrisch", "treu", "Brücke"]))
        #expect(CharacterStoryWriter.story(from: "I cannot help with that.") == nil)
    }

    @Test("The blueprint the user changed is the template: its entries, groups, formulas, dice and values")
    func changedBlueprint() async throws {
        let root = try await MockRoot.importTestData()
        let groupId = UUID()
        let group = ValueModel(id: groupId, name: "Werte", entries: [
            ValueEntryModel(id: UUID(), name: "HÄ", type: .number, value: "7"),
            ValueEntryModel(id: UUID(), name: "Gold", type: .number, value: "99"),
        ])
        let blueprint = ValueModel(id: UUID(), name: "Vorlage", entries: [
            ValueEntryModel(id: UUID(), name: "KÖR", type: .number, value: "3"),
            ValueEntryModel(id: UUID(), name: "Waffe", type: .text, value: "Axt"),
            ValueEntryModel(id: UUID(), name: "Werte", type: .text, value: "", valueId: groupId),
            ValueEntryModel(id: UUID(), name: "Leben", type: .number, value: "0"),
            ValueEntryModel(id: UUID(), name: "Tempo", type: .number, value: "8|2"),
            ValueEntryModel(id: UUID(), name: "Volk", type: .text, value: "Elf"),
        ])
        group.groupId = blueprint.id
        blueprint.entries[3].value = CharacterRuleSheet.linked("KÖR + HÄ", in: [blueprint, group])
        root.itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        root.itemController.replaceImportedModel(model: blueprint, isInsert: true, forceSave: true)
        let link = LinkBuilder.markdown(name: blueprint.name, module: .value, itemId: blueprint.id)
        root.ruleProvider = TestRuleProvider(rule: creationRule([
            "⚙ spread 8 on KÖR (8-8)", "⚙ spread 2 on HÄ (2-2)", "⚙ add 1 to Tempo", "⚙ choose Volk from Zwerg",
            "⚙ blueprint \(link)",
        ]))
        let model = CharacterGeneratorModel(steps: try #require(root.generatorSteps).withoutModel)
        model.begin()

        #expect(model.sheet.fields.map(\.name) == ["KÖR", "Waffe", "Leben", "Tempo", "Volk", "HÄ", "Gold"])
        #expect(model.values["leben"] == "10")
        // What the Rule leaves alone is the blueprint's; a bonus comes on top of it; a choice replaces it.
        #expect(model.values["gold"] == "99")
        #expect(model.values["waffe"] == "Axt")
        #expect(model.values["tempo"] == "9")
        #expect(model.values["volk"] == "Zwerg")
        model.name = "Neu"
        model.create()
        #expect(await awaitCondition { model.createdId != nil && !model.isPresented })

        let made = try #require(model.createdId.flatMap { root.itemController.itemSync(for: $0) })
        #expect(made.id != blueprint.id)
        #expect(made.name == "Neu")
        #expect(made.entries.map(\.name) == ["KÖR", "Waffe", "Werte", "Leben", "Tempo", "Volk", "Rule"])
        #expect(made.entries[0].value == "8")
        #expect(made.entries[1].value == "Axt")
        #expect(root.linkController.calculate(entry: made.entries[3]) == "10")
        #expect(made.entries[4].value == "9|2")
        #expect(made.entries[5].value == "Zwerg")
        let madeGroupId = try #require(made.entries[2].valueId)
        #expect(madeGroupId != groupId)
        let madeGroup = try #require(root.itemController.itemSync(for: madeGroupId))
        #expect(madeGroup.entries.map(\.value) == ["2", "99"])
        // The blueprint is left as it was.
        #expect(root.itemController.itemSync(for: groupId)?.entries.map(\.value) == ["7", "99"])
    }

    @Test("\"Edit Blueprint\" makes the blueprint once and the Rule names it; monsters get its values")
    func blueprintFromRule() async throws {
        let root = try await MockRoot.importTestData()
        let provider = TestRuleProvider(rule: creationRule(["⚙ spread 8 on KÖR (8-8)", "⚙ formula Leben = KÖR + 10"]))
        root.ruleProvider = provider

        let id = try #require(root.blueprintCharacter(ofRule: provider.rule.id))

        #expect(root.blueprintCharacter(ofRule: provider.rule.id) == id)
        #expect(provider.rule.blueprintLink?.contains(id.uuidString) == true)
        let blueprint = try #require(root.itemController.itemSync(for: id))
        #expect(blueprint.entries.map(\.name) == ["KÖR", "Leben"])
        blueprint.entries[0].value = "5"
        root.itemController.replaceImportedModel(model: blueprint, isInsert: false, forceSave: true)

        let ratId = try #require(await root.addCreature(
            ofRule: provider.rule.id, name: "Rat", description: "A large rat.", level: 2
        ))

        let rat = try #require(root.itemController.itemSync(for: ratId))
        #expect(ratId != id)
        #expect(rat.category == .monster)
        #expect(rat.level == 2)
        #expect(rat.entries.map(\.name) == ["KÖR", "Leben"])
        #expect(rat.entries[0].value == "5")
        #expect(root.linkController.calculate(entry: rat.entries[1]) == "15")
        #expect(root.blueprintCharacter(ofRule: UUID()) == nil)
    }
}

#endif
