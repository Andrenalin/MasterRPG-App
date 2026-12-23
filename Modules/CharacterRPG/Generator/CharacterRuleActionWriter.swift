// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG
import os.log

/// A Table the steps of a creation Rule link to, with its rows.
struct CharacterRuleTable: Sendable, Equatable {
    /// The link as the step writes it.
    var link: String
    var name: String
    var rows: [(name: String, content: String)]

    static func == (left: Self, right: Self) -> Bool {
        left.link == right.link && left.name == right.name && left.rows.elementsEqual(right.rows) { $0 == $1 }
    }
}

enum CharacterRuleWriterError: LocalizedError {
    case unavailable
    case nothingUsable

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "The chosen language model is not available.", bundle: .module)
        case .nothingUsable: String(localized: "The model found no actions in the Rule.", bundle: .module)
        }
    }
}

/// Reads the words of a creation Rule once into its action lines. The game master checks them; creating a Character then
/// runs them without a model.
enum CharacterRuleActionWriter {
    /// The longest content of a table row a request shows.
    private static let rowLength = 400

    /// The actions of each step, by the id of the step. The on-device model has a small context, so it reads one step at a
    /// time; Private Cloud Compute reads the whole Rule.
    static func write(
        _ rule: CharacterCreationRule, tables: [CharacterRuleTable], model: AdventureWriterModel
    ) async throws -> [UUID: [CharacterRuleAction]] {
        guard model.isAvailable else { throw CharacterRuleWriterError.unavailable }
        var result: [UUID: [CharacterRuleAction]] = [:]
        switch model {
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { throw CharacterRuleWriterError.unavailable }
            let session = LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
            let answer = try await respond(session, prompt: prompt(rule.steps, numbers: Array(rule.steps.indices), tables: tables, names: []))
            merge(answer, into: &result, rule: rule, tables: tables)
        case .onDevice:
            var names: [String] = []
            for (number, step) in rule.steps.enumerated() {
                try Task.checkCancellation()
                let words = CharacterRuleAction.words(of: step.text)
                let linked = tables.filter { words.contains($0.link) }
                let session = LanguageModelSession(
                    model: SystemLanguageModel(guardrails: .permissiveContentTransformations), instructions: instructions
                )
                do {
                    let answer = try await respond(session, prompt: prompt([step], numbers: [number], tables: linked, names: names))
                    merge(answer, into: &result, rule: rule, tables: linked, onlyStep: number)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // A step the small model fails on has no action; the game master writes it.
                    Logger(subsystem: "CharacterRPG", category: "RuleActions")
                        .notice("Rule actions: on-device request failed: \(String(describing: error), privacy: .public)")
                }
                names = result.values.flatMap { $0 }.compactMap(\.definedName)
            }
        }
        result = CharacterRuleCleanup.cleaned(result, rule: rule, tables: tables)
        guard result.values.contains(where: { !$0.isEmpty }) else { throw CharacterRuleWriterError.nothingUsable }
        return result
    }

    private static func respond(_ session: LanguageModelSession, prompt: String) async throws -> GeneratedCharacterActions {
        do {
            return try await session.respond(to: prompt, generating: GeneratedCharacterActions.self, options: GenerationOptions(temperature: 0.1)).content
        } catch {
            Logger(subsystem: "CharacterRPG", category: "RuleActions")
                .notice("Rule actions: request failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    // MARK: - Wording

    static let instructions = """
        You turn the steps of creating a character in a tabletop role-playing game into actions an app can run. The kinds:
        pick: one entry of a table becomes a value. Give the value's name and the table's number.
        choose: one of listed options becomes a value. Give the name and every option. Use count for more than one.
        spread: a total of points is split over named values, each with a minimum and a maximum. Give the names, the total in \
        amount, minimum and maximum.
        add: an amount is added to one of the named values. Give the names and the amount.
        set: a value is fixed. Give the name and the value.
        formula: a value is calculated from others. Give the name and the expression with + - * / only.
        An action that only counts in one case has whenName and whenValue: whenName is the name of a value chosen before, \
        whenValue exactly one of the options you gave for it.
        Each value has one name, everywhere the same: the one the formulas use. A short form and its word (KÖR and Körper) are \
        one value; never write both. The names of a spread are the values it is about; when a step only says how many there are, \
        they are the values the bonus tables and formulas name that no other spread has.
        A bonus "A, B or C +1" is one add action with the names A, B and C: it adds to one of them. Never write one add for each \
        of them, and never a choose for a bonus. "Any property" is one add with the names of all properties. When a table gives \
        a bonus for each option, write one add action for each row with its whenName and whenValue.
        Money, level, experience and points to spend later are set actions. Never add to a value that holds words.
        Choices made first (such as people and class) come before what depends on them. When a step refers to lists of names per \
        class or kind, write one choose action for each list with the same name and the case it counts for, each name of the \
        list as its own option. What a table lists for each option (abilities of a people) is a set action for each row. Write \
        only what the steps and tables say. Advice, a character's name and gender are no actions. Write names and values in the \
        language of the steps.
        \(UntrustedPromptText.instruction)
        """

    static func prompt(
        _ steps: [CharacterCreationRule.Step], numbers: [Int], tables: [CharacterRuleTable], names: [String]
    ) -> String {
        var lines: [String] = []
        if !tables.isEmpty {
            lines.append("The tables, each with its number:")
            let text = tables.enumerated().map { number, table in
                "Table \(number): \(table.name)\n" + table.rows.map { "- \($0.name): \($0.content.prefix(rowLength))" }.joined(separator: "\n")
            }
            lines.append(UntrustedPromptText.fenced(text.joined(separator: "\n")))
        }
        if !names.isEmpty {
            lines.append("Values named so far: \(names.joined(separator: ", ")).")
        }
        lines.append("The steps, each with its number:")
        lines.append(UntrustedPromptText.fenced(
            zip(numbers, steps).map { "Step \($0): \($1.title)\n\(CharacterRuleAction.words(of: $1.text))" }.joined(separator: "\n\n")
        ))
        lines.append("Write the actions.")
        return lines.joined(separator: "\n")
    }

    // MARK: - The answer

    private static func merge(
        _ answer: GeneratedCharacterActions, into result: inout [UUID: [CharacterRuleAction]], rule: CharacterCreationRule,
        tables: [CharacterRuleTable], onlyStep: Int? = nil
    ) {
        for draft in answer.actions {
            let number = onlyStep ?? draft.step
            guard rule.steps.indices.contains(number), let action = action(from: draft, tables: tables) else { continue }
            let id = rule.steps[number].id
            if result[id]?.contains(action) != true {
                result[id, default: []].append(action)
            }
        }
    }

    /// The action of one answer; `nil` when it lacks what its kind needs.
    static func action(from draft: GeneratedCharacterAction, tables: [CharacterRuleTable]) -> CharacterRuleAction? {
        func clean(_ text: String) -> String {
            text.replacing("\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = clean(draft.name)
        var seen = Set<String>()
        let names = draft.names.map(clean).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let value = clean(draft.value)
        let kind: CharacterRuleAction.Kind
        switch draft.kind {
        case "pick":
            guard !name.isEmpty, tables.indices.contains(draft.table) else { return nil }
            kind = .pick(name: name, table: tables[draft.table].link)
        case "choose":
            guard !name.isEmpty, !names.isEmpty else { return nil }
            kind = .choose(name: name, count: max(1, draft.amount), options: names)
        case "spread":
            guard !names.isEmpty, draft.amount > 0, draft.minimum >= 0, draft.maximum >= draft.minimum, draft.maximum > 0 else { return nil }
            kind = .spread(total: draft.amount, names: names, minimum: draft.minimum, maximum: draft.maximum)
        case "add":
            let targets = names.isEmpty && !name.isEmpty ? [name] : names
            guard !targets.isEmpty, draft.amount != 0 else { return nil }
            kind = .add(amount: draft.amount, names: targets)
        case "set":
            guard !name.isEmpty, !value.isEmpty else { return nil }
            kind = .set(name: name, value: value)
        case "formula":
            // "= KÖR + HÄ" as a table writes it.
            let expression = value.drop { $0 == "=" || $0 == " " }
            guard !name.isEmpty, !expression.isEmpty else { return nil }
            kind = .formula(name: name, expression: CharacterRuleSheet.cleaned(String(expression)))
        default:
            return nil
        }
        let condition = clean(draft.whenName).isEmpty || clean(draft.whenValue).isEmpty
            ? nil : CharacterRuleAction.Condition(name: clean(draft.whenName), value: clean(draft.whenValue))
        // A line that is not read back the same would be lost: it is left out here, where it can be seen.
        let action = CharacterRuleAction(kind, if: condition)
        return CharacterRuleAction(line: action.line) == action ? action : nil
    }
}

extension CharacterRuleAction {
    /// The value an action gives a name to; `nil` for the others.
    var definedName: String? {
        switch kind {
        case let .pick(name, _), let .choose(name, _, _), let .set(name, _), let .formula(name, _): name
        case let .spread(_, names, _, _): names.joined(separator: ", ")
        case .add, .blueprint: nil
        }
    }
}

@Generable
struct GeneratedCharacterActions {
    @Guide(description: "The actions in the order they are done")
    var actions: [GeneratedCharacterAction]
}

@Generable
struct GeneratedCharacterAction {
    @Guide(description: "The number of the step the action comes from")
    var step: Int
    @Guide(description: "The kind of the action", .anyOf(["pick", "choose", "spread", "add", "set", "formula"]))
    var kind: String
    @Guide(description: "The name of the value that is picked, chosen, set or calculated")
    var name: String
    @Guide(description: "The options of choose, or the names of spread and add")
    var names: [String]
    @Guide(description: "The points of spread, the amount of add, or how many to choose")
    var amount: Int
    @Guide(description: "The smallest value of each name of spread")
    var minimum: Int
    @Guide(description: "The largest value of each name of spread")
    var maximum: Int
    @Guide(description: "The value of set, or the expression of formula")
    var value: String
    @Guide(description: "The number of the table of pick")
    var table: Int
    @Guide(description: "The name of the value this action depends on, empty when it always counts")
    var whenName: String
    @Guide(description: "The option that value must have, empty when it always counts")
    var whenValue: String
}

#endif
