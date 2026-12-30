// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import NaturalLanguage

/// What a model wrote about a finished Character.
struct CharacterStory: Equatable, Sendable {
    var name = ""
    var description = ""
    var tags: [String] = []
}

/// Asks a model for the name, background story and tags of a Character whose choices and values are settled, so that the
/// story tells of the Character that is made.
enum CharacterStoryWriter {
    struct Request: Sendable, Equatable {
        /// What the choices and the Rule gave, such as ("Race", "Dwarf").
        var traits: [Trait]
        var strengths: [String]
        var weaknesses: [String]
        var concept: String
        /// The name the user typed; empty for one the model chooses.
        var name: String
        /// The first letter of a name the model chooses: the small model gave the same names again and again.
        var initial: String
        /// The language of the Rule in English ("German"), `nil` when it cannot be told.
        var language: String?

        struct Trait: Sendable, Equatable {
            var name: String
            var value: String
        }
    }

    /// The most letters of one trait: a list of equipment must not fill the context.
    private static let maximumTraitLength = 200
    private static let maximumTags = 5
    private static let initials = "ABDEFGHIKLMNORSTV"

    /// What is told about the Character of a run.
    /// - Parameter values: the values of the Character by name in lower case, as it will be saved.
    static func request(
        for run: CharacterRuleRun, values: [String: String], concept: String, name: String, language: String?,
        using generator: inout some RandomNumberGenerator
    ) -> Request {
        var traits: [Request.Trait] = []
        var seen = Set<String>()
        // Only what was chosen: given equipment, languages and gold, the model wrote an inventory instead of a past.
        for item in run.items where item.action.step.kind == .choice {
            let trait = item.action.step.name
            guard seen.insert(trait.lowercased()).inserted else { continue }
            // Entries that are values of their own (talents) have no list; their names stand for it.
            let value = item.action.step.entriesAreValues
                ? run.entryValues.filter { $0.list == trait }.map(\.name).joined(separator: ", ")
                : values[trait.lowercased()] ?? ""
            guard !value.isEmpty, Int(value) == nil else { continue }
            traits.append(.init(name: trait, value: String(value.prefix(maximumTraitLength))))
        }
        let ranked = run.pointValueNames.compactMap { value in values[value.lowercased()].flatMap { Int($0) }.map { (value, $0) } }
            .sorted { $0.1 > $1.1 }
        return Request(
            traits: traits,
            strengths: ranked.prefix(3).map(\.0),
            weaknesses: ranked.count > 4 ? ranked.suffix(2).map(\.0) : [],
            concept: String(concept.prefix(600)),
            name: name,
            initial: initials.randomElement(using: &generator).map(String.init) ?? "A",
            language: language
        )
    }

    /// The language the Rule is written in, in English.
    static func language(of rule: CharacterCreationRule) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(([rule.name] + rule.steps.flatMap { [$0.title, $0.text] }).joined(separator: "\n"))
        guard let code = recognizer.dominantLanguage?.rawValue else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: code)
    }

    static func write(_ request: Request, model: AdventureWriterModel) async throws -> CharacterStory {
        let text = try await CharacterModelText.answer(
            instructions: instructions(request), prompt: prompt(request), model: model, temperature: 0.9
        )
        guard let story = story(from: text) else { throw CharacterModelTextError.unreadable }
        return story
    }

    static func instructions(_ request: Request) -> String {
        var instructions = """
        You write the background of player characters for a tabletop role-playing game. \
        Keep to the facts given about the character. Do not mention numbers, levels or game rules.
        """
        if let language = request.language { instructions += " Write the name, the tags and the story in \(language)." }
        return instructions + " " + UntrustedPromptText.instruction
    }

    static func prompt(_ request: Request) -> String {
        // Words of a Rule, its Tables and the concept: fenced, so that a sentence in them is not taken for an order.
        var facts = request.traits.map { "- \($0.name): \($0.value)" }
        if !request.strengths.isEmpty { facts.append("- Good at: \(request.strengths.joined(separator: ", "))") }
        if !request.weaknesses.isEmpty { facts.append("- Weak at: \(request.weaknesses.joined(separator: ", "))") }
        if !request.concept.isEmpty { facts.append("Concept: \(request.concept)") }
        var lines = ["The character:", UntrustedPromptText.storyBlock(facts)]
        lines.append(request.name.isEmpty
            ? "Give a fitting fantasy name that starts with \(request.initial)."
            : "The character's name is \(request.name).")
        lines.append("")
        lines.append("Answer in exactly this form:")
        lines.append("Name: <the name>")
        lines.append("Tags: <three to five single words, separated by commas>")
        lines.append("Story: <five to eight sentences about looks, manner, past and a goal>")
        return lines.joined(separator: "\n")
    }

    /// The "Name:", "Tags:" and "Story:" of an answer; the story goes on to the end. `nil` without a story.
    static func story(from text: String) -> CharacterStory? {
        let plain = text.replacing("*", with: "")
        guard let start = plain.range(of: "Story:", options: .caseInsensitive) else { return nil }
        var story = CharacterStory()
        story.description = plain[start.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        for (name, value) in CharacterModelText.lines(of: String(plain[..<start.lowerBound])) {
            switch name.lowercased() {
            case "name" where story.name.isEmpty:
                story.name = String(value.prefix(60))
            case "tags":
                story.tags = Array(value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.prefix(maximumTags))
            default:
                break
            }
        }
        return story.description.isEmpty ? nil : story
    }
}

#endif
