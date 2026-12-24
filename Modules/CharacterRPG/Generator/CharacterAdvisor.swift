// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG

/// Asks a model what would make a fitting Character of a concept: which options of the choices, and which values matter.
/// The on-device model balances the Character; Private Cloud Compute also gives it a name, a story and tags. The rules stay
/// with `CharacterRuleRun.apply`.
enum CharacterAdvisor {
    struct Request: Sendable, Equatable {
        /// What kind of Character: typed by the user, or what a story says about a person. May be empty.
        var concept: String
        var ruleName: String
        var level: Int
        /// The choices with what they offer, by the name of the value.
        var choices: [Choice]
        /// The values points are spread on or added to.
        var values: [String]

        struct Choice: Sendable, Equatable {
            var name: String
            var options: [String]
        }
    }

    /// The most options of one choice and the most choices a request names: the small model has a context of 4,096 tokens.
    static let maximumOptions = 30
    static let maximumChoices = 12
    static let maximumValues = 30

    /// What the request asks of the run: its active choices and every value that gets points.
    static func request(for run: CharacterRuleRun, ruleName: String, concept: String) -> Request {
        var choices: [Request.Choice] = []
        var values: [String] = []
        var seen = Set<String>()
        for slot in run.activeSlots {
            guard let step = run.action(of: slot)?.step else { continue }
            switch step.kind {
            case .choice:
                let options = run.options(of: slot)
                guard options.count > 1, choices.count < maximumChoices else { continue }
                choices.append(Request.Choice(name: step.name, options: options.prefix(maximumOptions).map { String($0.prefix(60)) }))
            case .spread, .pool, .spend:
                for entry in run.pointLimits(of: slot).names where seen.insert(entry.name.lowercased()).inserted {
                    values.append(entry.name)
                }
            case .add:
                for name in step.options where seen.insert(name.lowercased()).inserted { values.append(name) }
            case .take, .set, .formula, .blueprint, .group:
                break
            }
        }
        return Request(
            concept: String(concept.prefix(600)), ruleName: ruleName, level: run.level, choices: choices,
            values: Array(values.prefix(maximumValues))
        )
    }

    static func advise(_ request: Request, model: AdventureWriterModel) async throws -> CharacterAdvice {
        guard model.isAvailable else { throw CharacterRuleWriterError.unavailable }
        let session: LanguageModelSession
        switch model {
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { throw CharacterRuleWriterError.unavailable }
            session = LanguageModelSession(model: AdventureWriterModel.PrivateCloud.model, instructions: instructions(model))
        case .onDevice:
            session = LanguageModelSession(instructions: instructions(model))
        }
        let answer = try await session.respond(
            to: prompt(request), generating: GeneratedCharacterAdvice.self, options: GenerationOptions(temperature: 0.8)
        ).content
        return advice(from: answer, model: model)
    }

    static func advice(from answer: GeneratedCharacterAdvice, model: AdventureWriterModel) -> CharacterAdvice {
        var advice = CharacterAdvice()
        for weight in answer.weights where advice.weights[weight.name.lowercased()] == nil {
            advice.weights[weight.name.lowercased()] = min(max(weight.weight, 1), 10)
        }
        for choice in answer.choices {
            let option = choice.option.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !option.isEmpty else { continue }
            advice.choices[choice.name.lowercased(), default: []].append(option)
        }
        advice.name = answer.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Texts are the rich tier: the small model's stories are thin and the on-device tier only balances.
        if model == .privateCloud {
            advice.description = answer.description.trimmingCharacters(in: .whitespacesAndNewlines)
            advice.tags = answer.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return advice
    }

    static func instructions(_ model: AdventureWriterModel) -> String {
        let texts = model == .privateCloud
            ? "Give a fitting name, a vivid description of five to eight sentences with looks, manner, past and a goal, and up to five tags."
            : "Give a fitting name; leave the description and the tags empty."
        return """
        You are a tabletop role-playing game expert. You make a character that fits its concept and plays well. \
        For every choice name one option, copied exactly from its list, that fits the concept and the other choices. \
        For every value give a weight from 1 to 10: how much this character needs it. \
        \(texts) Write in the language of the rules.
        """
    }

    static func prompt(_ request: Request) -> String {
        var lines = ["Rules: \(request.ruleName)", "Level: \(request.level)"]
        lines.append("Concept: \(request.concept.isEmpty ? "any; make an interesting character" : request.concept)")
        if !request.choices.isEmpty {
            lines.append("Choices:")
            lines += request.choices.map { "- \($0.name): \($0.options.joined(separator: "; "))" }
        }
        if !request.values.isEmpty { lines.append("Values: \(request.values.joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }
}

@Generable
struct GeneratedCharacterAdvice {
    @Guide(description: "The character's name")
    var name: String
    var description: String
    @Guide(description: "Short words for the character", .maximumCount(5))
    var tags: [String]
    @Guide(description: "One entry for every choice")
    var choices: [Choice]
    @Guide(description: "One entry for every value")
    var weights: [Weight]

    @Generable
    struct Choice {
        var name: String
        var option: String
    }

    @Generable
    struct Weight {
        var name: String
        @Guide(description: "1 to 10", .range(1...10))
        var weight: Int
    }
}

#endif
