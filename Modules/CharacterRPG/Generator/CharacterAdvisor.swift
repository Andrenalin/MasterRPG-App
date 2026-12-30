// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG

/// Asks a model what would make a fitting Character of a concept: which options of the choices, and which values matter.
/// The rules stay with `CharacterRuleRun.apply`; name and story are `CharacterStoryWriter`'s.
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
        // A choice below another one (the kind of spell caster) is offered with it: "Caster / Healer". On its own it is
        // only there once the dice chose its parent, so a concept could not ask for it.
        for slot in run.activeSlots where run.entry(of: slot) == nil {
            guard let action = run.action(of: slot), action.step.kind == .choice else { continue }
            let options = run.options(of: slot).flatMap { option in
                let below = subOptions(of: option, in: action)
                return below.isEmpty ? [option] : below.map { option + optionSeparator + $0 }
            }
            guard options.count > 1 else { continue }
            let shortened = options.map { String($0.prefix(60)) }
            // The same choice of several levels is asked once: each line of the answer counts for all of them.
            if let index = choices.firstIndex(where: { $0.name.lowercased() == action.step.name.lowercased() }) {
                let more = shortened.filter { !choices[index].options.contains($0) }
                choices[index].options = Array((choices[index].options + more).prefix(maximumOptions))
            } else if choices.count < maximumChoices {
                choices.append(Request.Choice(name: action.step.name, options: Array(shortened.prefix(maximumOptions))))
            }
        }
        return Request(
            concept: String(concept.prefix(600)), ruleName: ruleName, level: run.level, choices: choices,
            values: Array(run.pointValueNames.prefix(maximumValues))
        )
    }

    static let optionSeparator = " / "

    /// What can be chosen for `option` itself by a sub-step that chooses for the same value.
    private static func subOptions(of option: String, in action: CharacterRuleAction) -> [String] {
        action.substeps.filter { substep in
            let step = substep.step
            return step.kind == .choice && step.name.lowercased() == action.step.name.lowercased() && !step.conditions.isEmpty
                && step.conditions.allSatisfy {
                    $0.name.lowercased() == "entry" && $0.value.localizedCaseInsensitiveCompare(option) == .orderedSame
                }
        }.flatMap(\.step.options)
    }

    static func advise(_ request: Request, model: AdventureWriterModel) async throws -> CharacterAdvice {
        let text = try await CharacterModelText.answer(
            instructions: instructions, prompt: prompt(request), model: model, temperature: 0.8
        )
        let advice = advice(from: text, request: request)
        // A refusal is a plain answer too: it names nothing that was asked for.
        guard !advice.choices.isEmpty || !advice.weights.isEmpty else { throw CharacterModelTextError.unreadable }
        return advice
    }

    /// The "Name: value" lines of an answer. A line that names nothing that was asked for is left out, and so is an option
    /// the choice does not offer.
    static func advice(from text: String, request: Request) -> CharacterAdvice {
        var advice = CharacterAdvice()
        for (name, value) in CharacterModelText.lines(of: text) {
            let key = name.lowercased()
            let offering = request.choices.filter { $0.name.lowercased() == key }
            if !offering.isEmpty {
                let option = offering.lazy.flatMap(\.options).first { $0.localizedCaseInsensitiveCompare(value) == .orderedSame }
                // "Caster / Healer" picks both.
                if let option { advice.choices[key, default: []] += option.components(separatedBy: optionSeparator) }
            } else if advice.weights[key] == nil, request.values.contains(where: { $0.lowercased() == key }),
                      let weight = Int(value.prefix { $0.isNumber }) {
                advice.weights[key] = min(max(weight, 1), 10)
            }
        }
        return advice
    }

    static let instructions = """
    You are a tabletop role-playing game expert. You build a character that fits its concept and plays well. \
    Answer only with the lines asked for, one "Name: value" on each. \(UntrustedPromptText.instruction)
    """

    static func prompt(_ request: Request) -> String {
        // The Rule's name and the concept are fenced. The names of the choices are the lines the answer must repeat.
        let facts = [
            "Rules: \(request.ruleName)",
            "Concept: \(request.concept.isEmpty ? "any; make an interesting character" : request.concept)"
        ]
        var lines = [UntrustedPromptText.storyBlock(facts), "Level: \(request.level)"]
        lines.append("")
        lines.append("Answer with exactly these lines:")
        lines += request.choices.map { "\($0.name): <one of: \($0.options.joined(separator: "; "))>" }
        lines += request.values.map { "\($0): <1 to 10, how much this character needs it>" }
        return lines.joined(separator: "\n")
    }
}

#endif
