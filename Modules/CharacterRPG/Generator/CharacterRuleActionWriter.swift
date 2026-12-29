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
    /// The ids of the Table's entries by their names in lower case, to link what is taken from them.
    var entryIds: [String: UUID] = [:]
    /// The entries when the link is one to a list Rule; a list has no `rows`.
    var list: [CharacterRuleList.Entry] = []

    static func == (left: Self, right: Self) -> Bool {
        left.link == right.link && left.name == right.name && left.rows.elementsEqual(right.rows) { $0 == $1 }
            && left.entryIds == right.entryIds && left.list == right.list
    }

    /// What identifies the Table a link names: its id. The link text itself changes: a second link to one Table in a step is
    /// numbered anew when the editor writes the step back, and its words can be changed by hand.
    static func key(of link: String) -> String {
        guard let match = link.firstMatch(of: #/RPG://[^)]*?([0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12})/#) else { return link }
        return String(match.1).uppercased()
    }

    /// Whether `text` links to `table`, however the link is written.
    static func isLinked(_ table: CharacterRuleTable, in text: String) -> Bool {
        let key = key(of: table.link)
        return key == table.link ? text.contains(table.link) : text.range(of: key, options: .caseInsensitive) != nil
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

/// What reading a Rule gave: the steps of the entries that were read, and the entries a request failed on.
struct CharacterRuleReading: Equatable, Sendable {
    var steps: [UUID: [RuleStep]]
    var failedStepIds: [UUID] = []
}

/// Reads the words of a Rule once into typed steps. The game master checks them; creating a Character or raising its
/// level then runs them without a model.
enum CharacterRuleActionWriter {
    /// The longest content of a table row a request shows.
    private static let maximumRowLength = 400
    /// The characters the tables of one request may have, for Latin text: the on-device model has a context of 4,096 tokens
    /// for instructions, step, tables and answer together.
    static let onDeviceTableBudget = 3_600
    static let privateCloudTableBudget = 40_000

    /// The steps of each entry, by its id. The on-device model has a small context, so it reads one entry at a time, see
    /// `CharacterRuleOnDeviceReader`; Private Cloud Compute reads the whole Rule.
    static func write(
        _ rule: CharacterCreationRule, tables: [CharacterRuleTable], model: AdventureWriterModel, isLevelUp: Bool = false
    ) async throws -> CharacterRuleReading {
        guard model.isAvailable else { throw CharacterRuleWriterError.unavailable }
        var reading = CharacterRuleReading(steps: [:])
        let instructions = instructions + "\n" + (isLevelUp ? levelUpNote : creationNote)
        switch model {
        case .privateCloud:
            guard #available(anyAppleOS 27.0, *) else { throw CharacterRuleWriterError.unavailable }
            guard !AdventureWriterFailure.isQuotaReached(for: model) else { throw AdventureWriterFailure.privateCloud }
            let session = LanguageModelSession(model: AdventureWriterModel.PrivateCloud.model, instructions: instructions)
            let prompt = prompt(
                rule.steps, numbers: Array(rule.steps.indices), tables: tables, tableBudget: privateCloudTableBudget
            )
            do {
                merge(try await respond(session, prompt: prompt), into: &reading.steps, rule: rule, tables: tables)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = AdventureWriterFailure(error)
                if failure.stopsTheRun { throw failure }
                throw error
            }
        case .onDevice:
            for (number, step) in rule.steps.enumerated() where !step.text.isEmpty {
                try Task.checkCancellation()
                let linked = tables.filter { CharacterRuleTable.isLinked($0, in: step.text) }
                let named = rule.steps[..<number].flatMap { reading.steps[$0.id] ?? [] }
                let answer = try await CharacterRuleOnDeviceReader(
                    entry: step, number: number, tables: linked, choices: choices(in: named, tables: tables),
                    names: named.filter { $0.kind != .choice }.compactMap(\.definedName), isLevelUp: isLevelUp
                ).read()
                merge(GeneratedCharacterActions(actions: answer.actions), into: &reading.steps, rule: rule, tables: linked, onlyStep: number)
                // A step the small model fails on keeps what it has; the game master is told which.
                if answer.hasFailed { reading.failedStepIds.append(step.id) }
            }
        }
        reading.steps = CharacterRuleCleanup.cleaned(reading.steps, rule: rule, tables: tables)
        guard reading.steps.values.contains(where: { !$0.isEmpty }) else { throw CharacterRuleWriterError.nothingUsable }
        return reading
    }

    /// The values `steps` choose, each with its options: those listed, and the rows of the Table it is picked from.
    private static func choices(in steps: [RuleStep], tables: [CharacterRuleTable]) -> [CharacterRuleOnDeviceReader.Choice] {
        steps.filter { $0.kind == .choice }.map { step in
            var options = step.options
            for link in step.tables.map(\.link) {
                let key = CharacterRuleTable.key(of: link)
                if let table = tables.first(where: { CharacterRuleTable.key(of: $0.link) == key }) {
                    options += CharacterRuleRun.rows(of: table).map(\.value)
                }
            }
            return CharacterRuleOnDeviceReader.Choice(name: step.name, options: options)
        }
    }

    private static func respond(_ session: LanguageModelSession, prompt: String) async throws -> GeneratedCharacterActions {
        do {
            return try await session.respond(to: prompt, generating: GeneratedCharacterActions.self, options: GenerationOptions(temperature: 0.1)).content
        } catch {
            Logger(subsystem: "CharacterRPG", category: "RuleActions")
                .notice("Rule actions: request failed: \(String(describing: error), privacy: .private)")
            throw error
        }
    }

    // MARK: - Wording

    static let instructions = """
        You turn the steps of a tabletop role-playing game's rules into actions an app can run. The kinds:
        pick: one entry of a table becomes a value. Give the value's name and the table's number. Use count for more than one. \
        When the character gets as many entries as points it has, give the points' name in countFrom.
        take: every entry of a table is added to a value. Give the value's name and the table's number.
        choose: one of listed options becomes a value. Give the name and every option. Use count for more than one.
        spread: a total of points is split over named values, each with a minimum and a maximum. Give the names, the total in \
        amount, minimum and maximum.
        add: an amount is added to one of the named values. Give the names and the amount. Points a character gets (learning \
        or talent points) are add actions with one name.
        spend: points buy more of a value, each value at its own cost. Give the points' name in name, the values in names and \
        their costs in the same order in costs.
        set: a value is fixed. Give the name and the value.
        formula: a value is calculated from others. Give the name and the expression with + - * / only.
        An action that only counts from a level on has fromLevel; else 0.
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

    static let creationNote = "The steps are about creating a new character."
    static let levelUpNote = """
        The steps are about reaching a new level: they run once for every level the character gains. Say what is added at \
        each level; never set the level or experience.
        """

    /// How much of each row's text a request shows, so that the tables stay within `budget` characters: every row is in it,
    /// long texts are cut, and with very many rows only their names are left.
    static func rowLength(of tables: [CharacterRuleTable], budget: Int) -> Int {
        let rows = tables.reduce(0) { $0 + $1.rows.count }
        guard rows > 0 else { return maximumRowLength }
        let names = tables.reduce(0) { total, table in table.rows.reduce(total) { $0 + $1.name.count + 4 } }
        // Chinese, Japanese and Korean text costs about three times the tokens of Latin text.
        let sample = tables.flatMap(\.rows).prefix(20).map(\.content).joined().unicodeScalars.prefix(2_000)
        let isDense = !sample.isEmpty && sample.count(where: { $0.value >= 0x3040 }) * 2 > sample.count
        let budget = isDense ? budget / 3 : budget
        return max(0, min(maximumRowLength, (budget - names) / rows))
    }

    static func prompt(
        _ steps: [CharacterCreationRule.Step], numbers: [Int], tables: [CharacterRuleTable], tableBudget: Int
    ) -> String {
        var lines: [String] = []
        if !tables.isEmpty {
            lines.append("The tables, each with its number:")
            let rowLength = rowLength(of: tables, budget: tableBudget)
            let text = tables.enumerated().map { number, table in
                "Table \(number): \(table.name)\n" + table.rows.map { row in
                    rowLength > 0 ? "- \(row.name): \(row.content.prefix(rowLength))" : "- \(row.name)"
                }.joined(separator: "\n")
            }
            lines.append(UntrustedPromptText.fenced(text.joined(separator: "\n")))
        }
        lines.append("The steps, each with its number:")
        lines.append(UntrustedPromptText.fenced(
            zip(numbers, steps).map { "Step \($0): \($1.title)\n\($1.text)" }.joined(separator: "\n\n")
        ))
        lines.append("Write the actions.")
        return lines.joined(separator: "\n")
    }

    // MARK: - The answer

    private static func merge(
        _ answer: GeneratedCharacterActions, into result: inout [UUID: [RuleStep]], rule: CharacterCreationRule,
        tables: [CharacterRuleTable], onlyStep: Int? = nil
    ) {
        for draft in answer.actions {
            let number = onlyStep ?? draft.step
            guard rule.steps.indices.contains(number), let step = step(from: draft, tables: tables) else { continue }
            let id = rule.steps[number].id
            if result[id]?.contains(step) != true {
                result[id, default: []].append(step)
            }
        }
    }

    /// The step of one answer; `nil` when it lacks what its kind needs.
    static func step(from draft: GeneratedCharacterAction, tables: [CharacterRuleTable]) -> RuleStep? {
        func clean(_ text: String) -> String {
            text.replacing("\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = clean(draft.name)
        var seen = Set<String>()
        let names = draft.names.map(clean).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let value = clean(draft.value)
        let tableLink = tables.indices.contains(draft.table) ? tables[draft.table].link : nil
        let total = RuleStepLines.clamped(draft.amount)
        var step: RuleStep
        switch draft.kind {
        case "pick":
            guard !name.isEmpty, let tableLink else { return nil }
            step = RuleStep(kind: .choice, name: name, tables: [RuleStepTable(link: tableLink)], count: max(1, total),
                            countFrom: clean(draft.countFrom))
        case "take":
            guard !name.isEmpty, let tableLink else { return nil }
            step = RuleStep(kind: .take, name: name, tables: [RuleStepTable(link: tableLink)])
        case "choose":
            guard !name.isEmpty, !names.isEmpty else { return nil }
            step = RuleStep(kind: .choice, name: name, options: names, count: max(1, total), countFrom: clean(draft.countFrom))
        case "spread":
            guard !names.isEmpty, draft.amount > 0, draft.minimum >= 0, draft.maximum >= draft.minimum, draft.maximum > 0 else { return nil }
            step = RuleStep(kind: .spread, options: names, amount: total, minimum: RuleStepLines.clamped(draft.minimum),
                            maximum: RuleStepLines.clamped(draft.maximum))
        case "add":
            let targets = names.isEmpty && !name.isEmpty ? [name] : names
            guard !targets.isEmpty, draft.amount != 0 else { return nil }
            step = RuleStep(kind: .add, options: targets, amount: total)
        case "spend":
            let costs = zip(names, draft.costs).compactMap { name, cost in
                cost > 0 ? RuleStepCost(name: name, cost: RuleStepLines.clamped(cost)) : nil
            }
            guard !name.isEmpty, !costs.isEmpty else { return nil }
            step = RuleStep(kind: .spend, name: name, costs: costs)
        case "set":
            guard !name.isEmpty, !value.isEmpty else { return nil }
            step = RuleStep(kind: .set, name: name, expression: value)
        case "formula":
            // "= KÖR + HÄ" as a table writes it.
            let expression = value.drop { $0 == "=" || $0 == " " }
            guard !name.isEmpty, !expression.isEmpty else { return nil }
            step = RuleStep(kind: .formula, name: name, expression: CharacterRuleSheet.cleaned(String(expression)))
        default:
            return nil
        }
        if !clean(draft.whenName).isEmpty, !clean(draft.whenValue).isEmpty {
            step.conditions = [RuleStepCondition(name: clean(draft.whenName), value: clean(draft.whenValue))]
        }
        step.fromLevel = min(max(draft.fromLevel, 0), CharacterRuleAction.largestLevel)
        return step
    }
}

extension RuleStep {
    /// The value a step gives a name to; `nil` for the others.
    var definedName: String? {
        switch kind {
        case .choice, .take, .set, .formula: name
        case .spread: options.joined(separator: ", ")
        case .add, .pool, .spend, .blueprint, .group, .listEntry, .write: nil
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
    @Guide(description: "The kind of the action", .anyOf(["pick", "take", "choose", "spread", "add", "spend", "set", "formula"]))
    var kind: String
    @Guide(description: "The name of the value that is picked, chosen, set or calculated, or of the points of spend")
    var name: String
    @Guide(description: "The options of choose, or the names of spread, add and spend")
    var names: [String]
    @Guide(description: "For spend, the cost of each name in the same order; else empty")
    var costs: [Int]
    @Guide(description: "For pick and choose, the name of the points that say how many are taken; else empty")
    var countFrom: String
    @Guide(description: "The level from which the action counts, 0 when always")
    var fromLevel: Int
    @Guide(description: "The points of spread, the amount of add, or how many to choose")
    var amount: Int
    @Guide(description: "The smallest value of each name of spread")
    var minimum: Int
    @Guide(description: "The largest value of each name of spread")
    var maximum: Int
    @Guide(description: "The value of set, or the expression of formula")
    var value: String
    @Guide(description: "The number of the table of pick and take")
    var table: Int
    @Guide(description: "The name of the value this action depends on, empty when it always counts")
    var whenName: String
    @Guide(description: "The option that value must have, empty when it always counts")
    var whenValue: String
}

#endif
