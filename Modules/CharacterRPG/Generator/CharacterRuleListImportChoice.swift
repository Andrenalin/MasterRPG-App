// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// A Table a PDF import read and has not saved yet.
public struct CharacterRuleListCandidate: Sendable {
    public init(name: String, rows: [(name: String, content: String)], page: Int, isDice: Bool) {
        self.name = name
        self.rows = rows
        self.page = page
        self.isDice = isDice
    }

    public let name: String
    public let rows: [(name: String, content: String)]
    public let page: Int
    /// A die is rolled on it: it gives a random result and is nothing to learn or to buy.
    public let isDice: Bool
}

/// The Tables of a PDF import that become list Rules: which ones, what their class names mean and which values the
/// entries get. The Tables the rules for new characters and level-up name are chosen from the start.
@MainActor @Observable
public final class CharacterRuleListImportChoice {
    /// - Parameters:
    ///   - texts: the paragraphs of the chapters on character creation and level-up.
    ///   - computed: the names of the values a formula gives ("Laufen"): a Table of that name explains the value.
    ///   - language: the language of the book, which the lines of the entries are written in.
    ///   - classValue: the value that holds the class, when the book's steps choose one ("Klasse").
    ///   - classChoices: what the book's steps choose, by which "ZAW" or "Heiler" gets the value that holds it.
    public init(
        candidates: [CharacterRuleListCandidate], texts: [String], computed: [String], language: String = "de",
        classValue: String? = nil, classChoices: [(name: String, options: [String])] = []
    ) {
        self.candidates = candidates
        self.language = language
        let ids = candidates.map { _ in UUID() }
        self.ids = ids
        suggested = CharacterRuleListSuggestion.suggested(candidates, texts: texts, computed: computed)
        let tables = Dictionary(uniqueKeysWithValues: zip(ids, candidates).map { id, candidate in
            (id, CharacterRuleTable(link: "", name: candidate.name, rows: candidate.rows))
        })
        model = CharacterRuleListFillModel(
            ruleId: nil, tables: zip(ids, candidates).map { CharacterRuleTableChoice(id: $0, name: $1.name) },
            steps: CharacterRuleListSteps(table: { tables[$0.id] }, rule: { _ in nil }, save: { _, _ in })
        )
        model.classValueName = classValue ?? CharacterRuleListPlan.Words(language: language).classValue
        model.classOptions = classChoices.flatMap { choice in
            choice.options.map { CharacterRuleListFill.ClassOption(name: choice.name, value: $0) }
        }
        model.selection = Set(suggested.map { ids[$0] })
    }

    public let candidates: [CharacterRuleListCandidate]
    /// The indices of the Tables that were chosen from the start.
    public let suggested: Set<Int>
    public var isEmpty: Bool { candidates.isEmpty }

    /// The indices of the chosen Tables in `candidates`.
    public var selection: Set<Int> {
        get { Set(ids.indices.filter { model.selection.contains(ids[$0]) }) }
        set { model.selection = Set(newValue.filter(ids.indices.contains).map { ids[$0] }) }
    }

    let model: CharacterRuleListFillModel
    let ids: [UUID]
    let language: String
    /// The character sheet of the book's system, which proposes groups and values; set by the user.
    var hints = CharacterRuleSheetHints() {
        didSet {
            // A new sheet proposes anew.
            if hints != oldValue { changedPlans = [:] }
        }
    }
    /// The plans the user changed, by the index of the Table.
    var changedPlans: [Int: CharacterRuleListPlan] = [:]

    /// How the entries taken from the list of the Table `index` are written.
    public func plan(of index: Int) -> CharacterRuleListPlan {
        changedPlans[index] ?? proposedPlan(of: index)
    }

    private func proposedPlan(of index: Int) -> CharacterRuleListPlan {
        let candidate = candidates[index]
        let table = CharacterRuleTable(link: "", name: candidate.name, rows: candidate.rows)
        let steps = CharacterRuleListFill.steps(
            rows: CharacterRuleRun.rows(of: table), classes: model.classes, columns: model.columns, existing: []
        )
        return CharacterRuleListPlan.proposed(
            listName: candidate.name, entries: steps.map { ($0.title, $0.text) }, hints: hints, language: language
        )
    }

    /// The entries the saved Table `table`, the candidate `index`, gives a list that has `existing`, with the lines its
    /// plan reads.
    func steps(
        of table: CharacterRuleTable, candidate index: Int, existing: [CharacterCreationRule.Step]
    ) -> [CharacterCreationRule.Step] {
        let plan = plan(of: index)
        return CharacterRuleListFill.steps(
            rows: CharacterRuleRun.rows(of: table), classes: model.classes, columns: model.columns, existing: existing
        ).map { step in
            var step = step
            step.text = plan.completing(text: step.text, name: step.title, language: language)
            return step
        }
    }
}

public extension CharacterRootModel {
    /// The entries the saved Table `tableId` gives a list Rule that has `existing`, as `choice` says.
    @MainActor
    func listSteps(
        ofTable tableId: UUID, link: String, candidate: Int, choice: CharacterRuleListImportChoice,
        existing: [CharacterCreationRule.Step]
    ) -> [CharacterCreationRule.Step] {
        guard let table = ruleTable(tableId, link: link) else { return [] }
        return choice.steps(of: table, candidate: candidate, existing: existing)
    }
}

/// Which Tables of a book are lists a character takes from: talents, spells, weapons, armour.
enum CharacterRuleListSuggestion {
    /// A catalogue (many rows with requirements or values) that the chapters name more than once, or whose value a
    /// formula of them uses ("WB", "PA"). Of two Tables of one name the first one.
    static func suggested(_ candidates: [CharacterRuleListCandidate], texts: [String], computed: [String]) -> Set<Int> {
        let words = texts.flatMap { $0.split { !$0.isLetter }.map(String.init) }
        var stems: [String: Int] = [:]
        for word in words {
            stems[stem(word), default: 0] += 1
        }
        let written = Set(words)
        let computed = Set(computed.map { $0.lowercased() })
        var names = Set<String>()
        var result: Set<Int> = []
        for (index, candidate) in candidates.enumerated() {
            let name = candidate.name.lowercased()
            guard !candidate.isDice, candidate.rows.count >= minimumRows, !computed.contains(name), !names.contains(name) else {
                continue
            }
            let table = CharacterRuleTable(link: "", name: candidate.name, rows: candidate.rows)
            let rows = CharacterRuleRun.rows(of: table)
            let values = rows.map { CharacterRuleRowValues.values(in: $0.content) }
            guard zip(rows, values).count(where: { !$0.requirements.isEmpty || !$1.isEmpty }) * 2 >= rows.count else { continue }
            guard mentions(of: candidate.name, in: stems) >= minimumMentions || !codes(of: values).isDisjoint(with: written) else {
                continue
            }
            names.insert(name)
            result.insert(index)
        }
        return result
    }

    private static let minimumRows = 8
    private static let minimumMentions = 2
    /// Words of a Table's name that say what it is, not what is in it.
    private static let generic: Set<String> = ["list", "tabell", "tabl", "beispiel", "weiter", "magisch"]

    /// How often the chapters write a word of the name, or the start of one ("Talent" for "Talentbeschreibungen").
    private static func mentions(of name: String, in stems: [String: Int]) -> Int {
        let parts = name.split { !$0.isLetter }.map { stem(String($0)) }.filter { $0.count >= 4 && !generic.contains($0) }
        return parts.map { part in
            stems.reduce(0) { total, word in
                word.key == part || (word.key.count >= 6 && part.hasPrefix(word.key)) ? total + word.value : total
            }
        }.max() ?? 0
    }

    /// A word without its plural ending and its accents, in lower case.
    private static func stem(_ word: String) -> String {
        var stem = word.foldedKey
        for ending in ["en", "er", "e", "s", "n"] where stem.hasSuffix(ending) && stem.count - ending.count >= 4 {
            stem.removeLast(ending.count)
            break
        }
        return stem
    }

    /// The short names of values ("WB", "PA/GA") that at least half of the rows write.
    private static func codes(of rows: [[CharacterRuleRowValues.Value]]) -> Set<String> {
        var counts: [String: Int] = [:]
        for row in rows {
            let codes = row.flatMap { $0.name.split(separator: "/").map(String.init) }
                .filter { $0.wholeMatch(of: #/\p{Lu}{2,4}/#) != nil }
            for code in Set(codes) {
                counts[code, default: 0] += 1
            }
        }
        return Set(counts.filter { $0.value * 2 >= rows.count }.keys)
    }
}

#endif
