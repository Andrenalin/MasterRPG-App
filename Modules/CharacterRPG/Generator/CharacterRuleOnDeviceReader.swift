// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import GeneratorRPG
import os.log

/// Reads one entry of a Rule with the on-device model, in two steps: it first says which kinds of action the entry holds, then
/// each kind is read with its own small form. Asked for every kind at once, the small model fills every field: it splits a
/// point spread into one per value and drops parts of a formula. What it still gets wrong is checked against the words of the
/// entry and the values chosen before it.
struct CharacterRuleOnDeviceReader {
    var entry: CharacterCreationRule.Step
    var number: Int
    /// The Tables the entry links to.
    var tables: [CharacterRuleTable]
    /// The values chosen before this entry, with their options.
    var choices: [Choice]
    /// The other values named before this entry.
    var names: [String]
    var isLevelUp: Bool

    struct Choice: Equatable {
        var name: String
        var options: [String]
    }

    /// What was read, and whether a request failed: then the entry may hold more than that.
    struct Reading {
        var actions: [GeneratedCharacterAction] = []
        var hasFailed = false
    }

    private static let maximumResponseTokens = 600

    func read() async throws -> Reading {
        var reading = Reading()
        let kinds: [GeneratedRuleKind]
        do {
            let note = isLevelUp ? "\nThe steps are about reaching a new level: what the character gains then is a bonus." : ""
            kinds = try await respond(Self.classification + note, to: prompt, as: GeneratedRuleKinds.self).kinds
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Self.stopIfTheRunCannotGoOn(error)
            reading.hasFailed = true
            return reading
        }
        var read: Set<GeneratedRuleKind> = []
        for kind in kinds where read.insert(kind).inserted {
            try Task.checkCancellation()
            do {
                reading.actions += try await actions(of: kind)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Self.stopIfTheRunCannotGoOn(error)
                reading.hasFailed = true
            }
        }
        return reading
    }

    private static func stopIfTheRunCannotGoOn(_ error: any Error) throws {
        let failure = AdventureWriterFailure(error)
        if failure.stopsTheRun { throw failure }
    }

    private func respond<Answer: Generable>(_ instructions: String, to prompt: String, as type: Answer.Type) async throws -> Answer {
        // The default guardrails: the permissive ones only work for plain text, not for a generated type.
        let session = LanguageModelSession(instructions: instructions)
        do {
            return try await session.respond(
                to: prompt, generating: type,
                options: GenerationOptions(temperature: 0.1, maximumResponseTokens: Self.maximumResponseTokens)
            ).content
        } catch {
            Logger(subsystem: "CharacterRPG", category: "RuleActions")
                .notice("Rule actions: request failed: \(String(describing: error), privacy: .private)")
            throw error
        }
    }

    // MARK: - Wording

    static let classification = """
        You read one step of a tabletop role-playing game's rules and say what kind of action it holds. Usually it is one.
        split: a total of points is shared out over several values ("spread 10 points over A and B").
        formula: a value is calculated from other values ("X = A + 2").
        bonus: a value rises by an amount ("gets +1 on A", "you gain 3 points").
        fixed: a value starts at a given number ("starts with 5 coins", "begins at rank 2").
        choice: one of several options is picked for the character, from a list or a table.
        take: everything in a table is received.
        spend: points buy things that each have their own cost.
        none: advice, background, or a name or look the player makes up.
        \(UntrustedPromptText.instruction)
        """

    private static func extraction(of what: String) -> String {
        """
        You turn one step of a tabletop role-playing game's rules into \(what) an app can run. Write only what the step says, in \
        the words and language of the step.
        \(UntrustedPromptText.instruction)
        """
    }

    var prompt: String {
        var lines: [String] = []
        if !tables.isEmpty {
            lines.append("The tables, each with its number:")
            let rowLength = CharacterRuleActionWriter.rowLength(of: tables, budget: CharacterRuleActionWriter.onDeviceTableBudget)
            let text = tables.enumerated().map { number, table in
                "Table \(number): \(table.name)\n" + table.rows.map { row in
                    rowLength > 0 ? "- \(row.name): \(row.content.prefix(rowLength))" : "- \(row.name)"
                }.joined(separator: "\n")
            }
            lines.append(UntrustedPromptText.fenced(text.joined(separator: "\n")))
        }
        let known = choices.map { "\($0.name) (\($0.options.prefix(12).joined(separator: ", ")))" } + names
        if !known.isEmpty {
            lines.append("Values named so far:")
            lines.append(UntrustedPromptText.fenced(known.joined(separator: ", ")))
        }
        lines.append("The step:")
        lines.append(UntrustedPromptText.fenced("\(entry.title)\n\(entry.text)"))
        return lines.joined(separator: "\n")
    }

    // MARK: - The kinds

    private func actions(of kind: GeneratedRuleKind) async throws -> [GeneratedCharacterAction] {
        switch kind {
        case .split:
            let answer = try await respond(Self.extraction(of: "splits of points"), to: prompt, as: GeneratedRuleSplits.self)
            return answer.splits.map(action)
        case .formula:
            let answer = try await respond(Self.extraction(of: "formulas"), to: prompt, as: GeneratedRuleFormulas.self)
            return answer.formulas.compactMap(action)
        case .bonus:
            var answer = try await respond(Self.extraction(of: "bonuses"), to: prompt, as: GeneratedRuleBonuses.self)
            // The model likes to swap a word of the entry for a similar value named before: asked again without those names.
            if !names.isEmpty, !answer.bonuses.allSatisfy(isSaid) {
                var unnamed = self
                unnamed.names = []
                let again = try await respond(Self.extraction(of: "bonuses"), to: unnamed.prompt, as: GeneratedRuleBonuses.self)
                if again.bonuses.allSatisfy(isSaid) { answer = again }
            }
            return answer.bonuses.map(action)
        case .fixed:
            let answer = try await respond(Self.extraction(of: "starting values"), to: prompt, as: GeneratedRuleValues.self)
            return answer.values.compactMap(action)
        case .choice:
            return [action(try await respond(Self.extraction(of: "one choice"), to: prompt, as: GeneratedRuleChoice.self))]
        case .take:
            // A Table of bonuses per option is written from the Table itself; taking all of it would add every bonus.
            let table = tables.first { RuleBonusRow.rows(of: $0.rows) == nil }
            return table.map { [draft("take", name: entry.title, table: tables.firstIndex(of: $0) ?? 0)] } ?? []
        case .spend:
            let answer = try await respond(Self.extraction(of: "purchases"), to: prompt, as: GeneratedRuleSpend.self)
            return [draft("spend", name: answer.points, names: answer.names, costs: answer.costs)]
        case .none:
            return []
        }
    }

    /// Whether the entry's own words name every value of the bonus.
    func isSaid(_ bonus: GeneratedRuleBonus) -> Bool {
        let words = entry.title + " " + entry.text
        return bonus.names.allSatisfy { words.localizedStandardContains($0) }
    }

    func action(_ split: GeneratedRuleSplit) -> GeneratedCharacterAction {
        // Points that go to one value are a bonus.
        guard split.names.count > 1 else { return draft("add", names: split.names, amount: split.total) }
        // A step that names no upper limit allows all the points on one value.
        return draft(
            "spread", names: split.names, amount: split.total, minimum: split.minimum,
            maximum: split.maximum > 0 ? split.maximum : split.total
        )
    }

    func action(_ formula: GeneratedRuleFormula) -> GeneratedCharacterAction? {
        let expression = formula.expression.trimmingCharacters(in: .whitespaces)
        // "Vitality = Vitality + 3" is no formula: the bonus says it.
        guard !expression.localizedStandardContains(formula.name) else { return nil }
        return draft(Int(expression) == nil ? "formula" : "set", name: formula.name, value: expression)
    }

    func action(_ bonus: GeneratedRuleBonus) -> GeneratedCharacterAction {
        draft(
            "add", names: bonus.names, amount: bonus.amount, condition: condition(bonus.whenName, bonus.whenValue),
            fromLevel: bonus.fromLevel
        )
    }

    func action(_ value: GeneratedRuleValue) -> GeneratedCharacterAction? {
        guard value.value.localizedCaseInsensitiveCompare(value.name) != .orderedSame else { return nil }
        return draft(
            "set", name: value.name, value: value.value, condition: condition(value.whenName, value.whenValue),
            fromLevel: value.fromLevel
        )
    }

    func action(_ choice: GeneratedRuleChoice) -> GeneratedCharacterAction {
        var name = choice.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // What a Table offers: the names of its rows, and a dice table's results.
        let rows = tables.flatMap { $0.rows.map(\.name) + CharacterRuleRun.rows(of: $0).map(\.value) }
        func isRow(_ text: String) -> Bool { rows.contains { $0.localizedCaseInsensitiveCompare(text) == .orderedSame } }
        // The model likes to name a choice after its first option ("Elf"): the entry's title says what is chosen.
        if name.isEmpty || isRow(name) || choice.options.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }),
           !entry.title.isEmpty {
            name = entry.title
        }
        let countFrom = choice.countFrom.localizedCaseInsensitiveCompare(name) != .orderedSame && entry.text.localizedStandardContains(choice.countFrom)
            ? choice.countFrom : ""
        let condition = condition(choice.whenName, choice.whenValue)
        // Options of its own that no linked Table offers: the Table is not what is chosen from.
        guard !tables.isEmpty, choice.options.isEmpty || choice.options.contains(where: isRow) else {
            return draft("choose", name: name, names: choice.options, amount: choice.count, countFrom: countFrom,
                         condition: condition, fromLevel: choice.fromLevel)
        }
        return draft("pick", name: name, amount: choice.count, countFrom: countFrom,
                     table: tables.indices.contains(choice.table) ? choice.table : 0, condition: condition,
                     fromLevel: choice.fromLevel)
    }

    // MARK: - Conditions

    /// The case an action counts in. The model names it loosely ("Elfen", or "new level"), so it is matched with the options
    /// of the values chosen before; a case no choice of this Rule has is kept only when the entry names it as a word of its
    /// own, such as the class of a level-up.
    func condition(_ whenName: String, _ whenValue: String) -> RuleStepCondition? {
        func starts(_ word: some StringProtocol, with option: String) -> Bool {
            option.count >= 3 && word.lowercased().hasPrefix(option.lowercased())
        }
        for said in [whenValue, whenName] {
            for choice in choices {
                if let option = choice.options.first(where: { starts(said, with: $0) }) {
                    return RuleStepCondition(name: choice.name, value: option)
                }
            }
        }
        // "Elves get +1": the one option the entry names, when it names no other.
        let words = entry.text.split { !$0.isLetter }
        let named = choices.flatMap { choice in
            choice.options.filter { option in words.contains { starts($0, with: option) } }
                .map { RuleStepCondition(name: choice.name, value: $0) }
        }
        if named.count == 1 { return named.first }
        let known = choices.contains { $0.name.localizedCaseInsensitiveCompare(whenName) == .orderedSame }
        guard named.isEmpty, !known, !whenName.isEmpty, whenValue.first?.isUppercase == true,
              whenName.localizedCaseInsensitiveCompare(whenValue) != .orderedSame,
              words.contains(where: { $0 == whenValue[...] }) else { return nil }
        return RuleStepCondition(name: whenName, value: whenValue)
    }

    private func draft(
        _ kind: String, name: String = "", names: [String] = [], costs: [Int] = [], amount: Int = 0, minimum: Int = 0,
        maximum: Int = 0, value: String = "", countFrom: String = "", table: Int = -1, condition: RuleStepCondition? = nil,
        fromLevel: Int = 0
    ) -> GeneratedCharacterAction {
        GeneratedCharacterAction(
            step: number, kind: kind, name: name, names: names, costs: costs, countFrom: countFrom, fromLevel: fromLevel,
            amount: amount, minimum: minimum, maximum: maximum, value: value, table: table,
            whenName: condition?.name ?? "", whenValue: condition?.value ?? ""
        )
    }
}

@Generable
enum GeneratedRuleKind: String {
    case split, formula, bonus, fixed, choice, take, spend, none
}

@Generable
struct GeneratedRuleKinds {
    @Guide(description: "The kinds of action the step holds, usually one")
    var kinds: [GeneratedRuleKind]
}

@Generable
struct GeneratedRuleSplits {
    var splits: [GeneratedRuleSplit]
}

@Generable
struct GeneratedRuleSplit {
    @Guide(description: "Every value the points are shared out over")
    var names: [String]
    @Guide(description: "The points to share out")
    var total: Int
    @Guide(description: "The lowest a value may be")
    var minimum: Int
    @Guide(description: "The highest a value may be")
    var maximum: Int
}

@Generable
struct GeneratedRuleFormulas {
    var formulas: [GeneratedRuleFormula]
}

@Generable
struct GeneratedRuleFormula {
    @Guide(description: "The calculated value")
    var name: String
    @Guide(description: "The whole right side, with every value and number")
    var expression: String
}

@Generable
struct GeneratedRuleBonuses {
    var bonuses: [GeneratedRuleBonus]
}

@Generable
struct GeneratedRuleBonus {
    @Guide(description: "The value that rises; all of them when one of several may be raised")
    var names: [String]
    var amount: Int
    @Guide(description: "Empty, or the chosen value the bonus depends on")
    var whenName: String
    @Guide(description: "Empty, or the option that value must have")
    var whenValue: String
    @Guide(description: "0, or the level it counts from")
    var fromLevel: Int
}

@Generable
struct GeneratedRuleValues {
    var values: [GeneratedRuleValue]
}

@Generable
struct GeneratedRuleValue {
    var name: String
    @Guide(description: "The number or word it starts with")
    var value: String
    @Guide(description: "Empty, or the chosen value this depends on")
    var whenName: String
    @Guide(description: "Empty, or the option that value must have")
    var whenValue: String
    @Guide(description: "0, or the level it counts from")
    var fromLevel: Int
}

@Generable
struct GeneratedRuleChoice {
    @Guide(description: "What is chosen, such as Class")
    var name: String
    @Guide(description: "Every option the step lists; empty when a table lists them")
    var options: [String]
    @Guide(description: "The number of the table with the options, else -1")
    var table: Int
    @Guide(description: "How many are chosen")
    var count: Int
    @Guide(description: "The name of the points that say how many, else empty")
    var countFrom: String
    @Guide(description: "Empty, or the chosen value this depends on")
    var whenName: String
    @Guide(description: "Empty, or the option that value must have")
    var whenValue: String
    @Guide(description: "0, or the level it counts from")
    var fromLevel: Int
}

@Generable
struct GeneratedRuleSpend {
    @Guide(description: "The name of the points that are spent")
    var points: String
    @Guide(description: "The things the points buy")
    var names: [String]
    @Guide(description: "The cost of each thing, in the same order")
    var costs: [Int]
}

#endif
