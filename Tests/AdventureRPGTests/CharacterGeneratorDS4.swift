// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import RuleRPG

/// The Dungeonslayers 4 creation Rule of the debug resources, imported once, and what its book asks of a Character of
/// level 1.
@MainActor
enum CharacterGeneratorDS4 {
    static let packageName = "DS4-CharacterCreation"

    static let attributes = ["Körper", "Agilität", "Geist"]
    static let properties = ["Stärke", "Härte", "Bewegung", "Geschick", "Verstand", "Aura"]
    /// The two properties a class can put its bonus on.
    static let classValues = [
        "Krieger": ["Stärke", "Härte"], "Späher": ["Bewegung", "Geschick"], "Zauberwirker": ["Verstand", "Aura"],
    ]

    private static var loaded: Task<AdventureRootModel, any Error>?

    /// The generator of the imported Rule, with the real modules.
    static func steps() async throws -> CharacterGeneratorSteps {
        try #require(try await root().characterRoot.generatorSteps)
    }

    static func root() async throws -> AdventureRootModel {
        if loaded == nil {
            loaded = Task {
                let root = try await MockRoot.importTestData(packageName, itemCounter: 0)
                let url = try #require(ResourcesDebug.bundle.url(forResource: packageName, withExtension: "gmz"))
                _ = try await root.ruleRoot.importControllable.importUrl(from: url).value
                return root
            }
        }
        return try #require(try await loaded?.value)
    }

    /// A new Character of the Rule rolled without a model, to stand for a sheet the game master made.
    static func sheetCharacter(named name: String) async throws -> UUID {
        var steps = try await steps()
        steps.availableModels = { [] }
        let model = CharacterGeneratorModel(steps: steps)
        model.begin()
        model.name = name
        model.create()
        _ = await awaitCondition { model.createdId != nil }
        return try #require(model.createdId)
    }

    /// The values a saved Character shows, by name in lower case: numbers calculated.
    static func values(of character: ValueModel, in root: AdventureRootModel) -> [String: String] {
        var values: [String: String] = [:]
        for entry in character.entries where entry.valueId == nil {
            values[entry.name.lowercased()] = entry.type == .number
                ? root.characterRoot.linkController.calculate(entry: entry)
                : ValueEntryModel.baseText(of: entry.value)
        }
        return values
    }

    /// What the book does not allow in the values of a Character, by name in lower case.
    static func problems(of values: [String: String]) -> [String] {
        func text(_ name: String) -> String { values[name.lowercased()] ?? "" }
        func number(_ name: String) -> Int { Int(text(name)) ?? -100 }
        var problems: [String] = []
        for name in attributes where !(4...8).contains(number(name)) {
            problems.append("\(name) \(number(name)) is not 4 to 8")
        }
        let attributeSum = attributes.map(number).reduce(0, +)
        if attributeSum != 20 { problems.append("attributes add up to \(attributeSum), not 20") }
        for name in properties where !(0...6).contains(number(name)) {
            problems.append("\(name) \(number(name)) is not 0 to 6")
        }
        // 8 points, the bonus of the race and that of the class.
        let propertySum = properties.map(number).reduce(0, +)
        if propertySum != 10 { problems.append("properties add up to \(propertySum), not 10") }

        let formulas = [
            ("Lebenskraft", number("Körper") + number("Härte") + 10),
            ("Initiative", number("Agilität") + number("Bewegung")),
            ("Schlagen", number("Körper") + number("Stärke")),
            ("Schießen", number("Agilität") + number("Geschick")),
            ("Zaubern", number("Geist") + number("Aura")),
        ]
        for (name, expected) in formulas where number(name) != expected {
            problems.append("\(name) is \(number(name)), not \(expected)")
        }

        if !["Elf", "Mensch", "Zwerg"].contains(text("Volk")) { problems.append("race '\(text("Volk"))'") }
        let characterClass = String(text("Klasse").prefix { $0 != "," })
        if classValues[characterClass] == nil { problems.append("class '\(text("Klasse"))'") }
        if (characterClass == "Zauberwirker") == text("Zaubersprüche").isEmpty {
            problems.append("\(characterClass) with spells '\(text("Zaubersprüche"))'")
        }
        let talents = text("Talente").split(separator: ",").count
        if talents < 1 { problems.append("no talent") }
        return problems
    }

    /// Whether the two values of the class are on average at least as high as the other four: a warrior is strong, a caster
    /// has Aura and Verstand.
    static func classValuesLead(_ values: [String: String]) -> Bool {
        let characterClass = String((values["klasse"] ?? "").prefix { $0 != "," })
        guard let own = classValues[characterClass] else { return false }
        func mean(_ names: [String]) -> Double {
            Double(names.map { Int(values[$0.lowercased()] ?? "") ?? 0 }.reduce(0, +)) / Double(max(1, names.count))
        }
        return mean(own) >= mean(properties.filter { !own.contains($0) })
    }
}

#endif
