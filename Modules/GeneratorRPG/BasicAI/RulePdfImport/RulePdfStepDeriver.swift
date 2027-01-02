// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// A Table of the book as the step deriver reads it.
public struct RulePdfTableContent: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public var name: String
        public var content: String

        public init(name: String, content: String) {
            self.name = name
            self.content = content
        }
    }

    public var name: String
    public var page: Int
    public var rows: [Row]

    public init(name: String, page: Int, rows: [Row]) {
        self.name = name
        self.page = page
        self.rows = rows
    }
}

/// A typed step found by code in a chapter, with the paragraph it comes from.
public struct RulePdfDerivedStep: Sendable, Equatable {
    /// Index into the paragraphs of the chapter.
    public var paragraph: Int
    /// A short name of the step, made of its values.
    public var title: String
    /// Its Tables are named by `RulePdfStepDeriver.tableLink(_:)`: their numbers in the tables given and in `lists`.
    public var step: RuleStep
    /// The steps that run for each entry `step` takes, with their titles.
    public var substeps: [Substep] = []

    public struct Substep: Sendable, Equatable {
        public var title: String
        public var step: RuleStep

        public init(title: String, step: RuleStep) {
            self.title = title
            self.step = step
        }
    }

    public init(paragraph: Int, title: String, step: RuleStep, substeps: [Substep] = []) {
        self.paragraph = paragraph
        self.title = title
        self.step = step
        self.substeps = substeps
    }
}

/// What code derived from a book.
public struct RulePdfDerivation: Sendable, Equatable {
    /// The steps of each chapter.
    public var creation: [RulePdfDerivedStep] = []
    public var levelUp: [RulePdfDerivedStep] = []
    /// Tables read from the text for the steps (spells by class, hero classes): numbered after the tables given.
    public var lists: [RulePdfTableContent] = []

    public init(creation: [RulePdfDerivedStep] = [], levelUp: [RulePdfDerivedStep] = [], lists: [RulePdfTableContent] = []) {
        self.creation = creation
        self.levelUp = levelUp
        self.lists = lists
    }
}

/// Reads the steps of creating a character and of a level-up from the structure of a rulebook: its Tables (bonuses, classes,
/// formulas, talents), its spell lists and the numbers its sentences name (points, gains, costs). What it cannot read it
/// leaves to the model and the game master; it never invents a number.
public enum RulePdfStepDeriver {
    /// How a step names the Table with this number.
    public static func tableLink(_ number: Int) -> String {
        "table:\(number)"
    }

    /// The number a link of `tableLink` names.
    public static func tableNumber(_ link: String) -> Int? {
        link.hasPrefix("table:") ? Int(link.dropFirst(6)) : nil
    }

    /// The steps of the chapters of a book that was read.
    public static func derive(
        chapters: [RulePdfChapter], tables: [RulePdfTableContent], text: AdventureText, language: String
    ) -> RulePdfDerivation {
        derive(chapters: chapters, tables: tables, book: RulePdfChapterFinder.paragraphs(of: text), language: language)
    }

    /// - Parameter book: the paragraphs of the whole book, for lists that stand outside the chapters.
    public static func derive(
        chapters: [RulePdfChapter], tables: [RulePdfTableContent], book: [RulePdfParagraph], language: String
    ) -> RulePdfDerivation {
        let words = Words(language: language)
        var derivation = RulePdfDerivation()
        let spellLists = spellLists(in: book, words: words)
        let heroLevel = chapters.first { $0.kind == .levelUp }.flatMap { heroClassLevel(in: ruleText($0))?.level }
        // The book's overview of classes and their hero classes; else what each hero class asks for.
        let heroClasses = heroLevel.flatMap { heroClassOverview(in: book, level: $0, words: words) }
            ?? heroClassList(in: book, words: words)
        derivation.lists = spellLists.map(\.list) + (heroClasses.map { [$0] } ?? [])
        let spells = spellLists.enumerated().map { (className: $1.className, table: tables.count + $0) }
        let heroTable = heroClasses.map { _ in tables.count + spellLists.count }

        var facts = Facts()
        if let chapter = chapters.first(where: { $0.kind == .creation }) {
            derivation.creation = creationSteps(
                chapter, tables: tables, spells: spells, book: book, words: words, facts: &facts
            )
        }
        if let chapter = chapters.first(where: { $0.kind == .levelUp }) {
            derivation.levelUp = levelUpSteps(
                chapter, tables: tables, spells: spells, heroTable: heroTable, words: words, facts: &facts
            )
            if let creation = chapters.first(where: { $0.kind == .creation }) {
                derivation.creation += startValues(creation, levelUp: derivation, chapters: chapters, words: words)
            }
        }
        // Lists no step uses are not made.
        let used = Set((derivation.creation + derivation.levelUp).flatMap { $0.step.tables.compactMap { tableNumber($0.link) } })
        var kept: [RulePdfTableContent] = []
        var numbers: [Int: Int] = [:]
        for (offset, list) in derivation.lists.enumerated() where used.contains(tables.count + offset) {
            numbers[tables.count + offset] = tables.count + kept.count
            kept.append(list)
        }
        derivation.lists = kept
        func renumbered(_ steps: [RulePdfDerivedStep]) -> [RulePdfDerivedStep] {
            steps.map { derived in
                var derived = derived
                derived.step = derived.step.mappingLinks { link in
                    tableNumber(link).flatMap { numbers[$0] }.map(tableLink) ?? link
                }
                return derived
            }
        }
        derivation.creation = renumbered(derivation.creation)
        derivation.levelUp = renumbered(derivation.levelUp)
        return derivation
    }

    // MARK: - What a book's words are

    struct Words {
        let talents: String
        let spells: String
        let school: String
        let heroClass: String
        let level: String

        init(language: String) {
            switch language.prefix(2) {
            case "de": (talents, spells, school, heroClass, level) = ("Talente", "Zaubersprüche", "Zauberschule", "Heldenklasse", "Stufe")
            case "th": (talents, spells, school, heroClass, level) = ("พรสวรรค์", "คาถา", "สายเวท", "คลาสวีรชน", "เลเวล")
            default: (talents, spells, school, heroClass, level) = ("Talents", "Spells", "School of Magic", "Hero Class", "Level")
            }
        }
    }

    /// What the creation chapter told, which the level-up chapter builds on.
    struct Facts {
        /// The values that are chosen, with their options.
        var choices: [(name: String, options: [String])] = []
        /// The names points were spread on, one list for each spread.
        var spreads: [[String]] = []
        /// The calculated values.
        var formulas: [String] = []
        /// The class that casts spells: its value and name.
        var caster: (name: String, value: String)?
        /// The name of the talent points.
        var talentPoints: String?
        /// The value that names the school of a spell caster.
        var school: String?
    }

    // MARK: - Creation

    private static func creationSteps(
        _ chapter: RulePdfChapter, tables: [RulePdfTableContent], spells: [(className: String, table: Int)],
        book: [RulePdfParagraph], words: Words, facts: inout Facts
    ) -> [RulePdfDerivedStep] {
        let text = ruleText(chapter)
        let pages = chapter.firstPage...max(chapter.firstPage, chapter.lastPage)
        let near = tables.indices.filter { pages.contains(tables[$0].page) }
        var steps: [RulePdfDerivedStep] = []
        func add(_ paragraph: Int, _ step: RuleStep, title: String? = nil) {
            steps.append(RulePdfDerivedStep(paragraph: paragraph, title: title ?? self.title(of: step), step: step))
        }

        // Choices: a short Table of options the chapter names ("Volk", "Klasse").
        var seen: Set<String> = []
        for number in near {
            let table = tables[number]
            guard isOptionTable(table), let paragraph = paragraph(naming: table.name, in: chapter),
                  seen.insert(table.name.lowercased()).inserted else { continue }
            let options = table.rows.map { expanded($0.name, in: chapter) }
            facts.choices.append((table.name, options))
            // A short form ("Zauberw.") cannot be the value: the options are written out.
            if options == table.rows.map(\.name) {
                add(paragraph, RuleStep(kind: .choice, name: table.name, tables: [RuleStepTable(link: tableLink(number))]))
            } else {
                add(paragraph, RuleStep(kind: .choice, name: table.name, options: options))
            }
        }
        steps.sort { $0.paragraph < $1.paragraph }

        // The school of a spell caster: classes of the spell lists that are no option of a choice.
        facts.caster = caster(in: text, choices: facts.choices)
        let casterConditions = facts.caster.map { [RuleStepCondition(name: $0.name, value: $0.value)] } ?? []
        let schools = spells.map(\.className).filter { name in
            !facts.choices.contains { $0.options.contains { RuleBonusRow.isSameWord($0, name) } }
        }
        if schools.count > 1 {
            facts.school = words.school
            facts.choices.append((words.school, schools))
            let paragraph = text.first { item in schools.contains { item.text.localizedCaseInsensitiveContains($0) } }?.index ?? 0
            add(paragraph, RuleStep(kind: .choice, name: words.school, options: schools, conditions: casterConditions))
        }

        // Points spread on values the sentence names, then on the properties the bonuses name.
        let bonusTables: [(number: Int, rows: [RuleBonusRow])] = near.compactMap { number in
            RuleBonusRow.rows(of: tables[number].rows.map { ($0.name, $0.content) }).map { (number, $0) }
        }
        let options = facts.choices.flatMap(\.options)
        let spreads = pointSentences(in: text)
        for spread in spreads {
            let names = enumeration(in: spread.text).filter { name in
                !options.contains { RuleBonusRow.isSameWord($0, name) }
            }
            // An example that shares out the points of some of the values is no spread of its own.
            guard names.count > 1, !facts.spreads.contains(where: { found in names.allSatisfy(found.contains) }) else { continue }
            let maximum = maximum(near: spread.index, in: text) ?? spread.points
            let minimum = minimum(of: names, maximum: maximum, in: book) ?? 0
            facts.spreads.append(names)
            add(spread.index, RuleStep(kind: .spread, options: names, amount: spread.points, minimum: minimum, maximum: maximum))
        }
        let named = unique(bonusTables.flatMap { $0.rows.flatMap(\.names) }.filter { $0.split(separator: " ").count == 1 })
        let rest = named.filter { name in !facts.spreads.contains { $0.contains(name) } }
        for spread in spreads where enumeration(in: spread.text).filter({ name in !options.contains { RuleBonusRow.isSameWord($0, name) } }).count < 2 {
            guard rest.count > 1, facts.spreads.count < 2 else { continue }
            let maximum = maximum(near: spread.index, in: text) ?? spread.points
            facts.spreads.append(rest)
            add(spread.index, RuleStep(kind: .spread, options: rest, amount: spread.points, maximum: maximum))
        }

        // The bonuses of each people and class.
        for bonus in bonusTables {
            guard let choice = facts.choices.first(where: { choice in
                bonus.rows.filter { row in choice.options.contains { RuleBonusRow.isSameWord($0, row.option) } }.count > 1
            }) else { continue }
            let paragraph = paragraph(showing: tables[bonus.number], in: chapter)
            for step in RuleBonusRow.steps(of: bonus.rows, choice: choice, spreads: facts.spreads) {
                add(paragraph, step)
            }
        }

        // What each people is given ("Volksfähigkeiten: …", "1 Talentpunkt").
        let gains = gainsFound(in: text)
        for number in near {
            steps += abilitySteps(tables[number], number: number, choices: facts.choices, chapter: chapter, gains: gains)
        }

        // Money to start with.
        if let money = money(in: text) {
            add(money.index, RuleStep(kind: .set, name: money.name, expression: String(money.amount)))
        }
        // Gains at the start (a talent point).
        for gain in gains {
            add(gain.index, RuleStep(kind: .add, options: [gain.name], amount: gain.amount))
            if gain.isTalent { facts.talentPoints = gain.name }
        }

        // The first spell.
        if !spells.isEmpty, let sentence = text.first(where: { isFirstSpell($0.text) }) {
            let tables = spells.map { spell in
                RuleStepTable(
                    link: tableLink(spell.table),
                    condition: facts.school.map { RuleStepCondition(name: $0, value: spell.className) }
                )
            }
            add(sentence.index, RuleStep(kind: .choice, name: words.spells, tables: tables, conditions: casterConditions))
        }

        // The first talent.
        if let points = facts.talentPoints, let number = talentTable(tables),
           let sentence = text.first(where: { $0.text.contains(points) }) {
            add(sentence.index, RuleStep(
                kind: .choice, name: words.talents, tables: [RuleStepTable(link: tableLink(number))], countFrom: points
            ))
        }

        // The calculated values: a Table of "= …" rows, else "Name = …" in the text.
        var formulas: [(index: Int, name: String, expression: String)] = []
        for number in near where isFormulaTable(tables[number]) {
            let paragraph = paragraph(naming: tables[number].name, in: chapter) ?? 0
            for row in tables[number].rows {
                // A row without "=" can hold the next formula too, where two stand in one line of the page.
                let bare = bareFormulas(in: "\(row.name) \(row.content)")
                if !bare.isEmpty {
                    formulas += bare.map { (paragraph, $0.name, $0.expression) }
                } else if let expression = expression(of: row.content) {
                    formulas.append((paragraph, row.name, expression))
                }
            }
        }
        if formulas.isEmpty {
            formulas = text.flatMap { item in formulaLines(in: item.text).map { (item.index, $0.name, $0.expression) } }
        }
        if formulas.isEmpty {
            // One such sum in a sentence is an example; a paragraph of them is the list of formulas.
            formulas = text.flatMap { item in
                let found = bareFormulas(in: item.text)
                return found.count < minimumBareFormulas ? [] : found.map { (item.index, $0.name, $0.expression) }
            }
        }
        for formula in formulas where !facts.formulas.contains(formula.name) {
            facts.formulas.append(formula.name)
            add(formula.index, RuleStep(kind: .formula, name: formula.name, expression: formula.expression))
        }
        return steps
    }

    // MARK: - Level-up

    private static func levelUpSteps(
        _ chapter: RulePdfChapter, tables: [RulePdfTableContent], spells: [(className: String, table: Int)],
        heroTable: Int?, words: Words, facts: inout Facts
    ) -> [RulePdfDerivedStep] {
        let text = ruleText(chapter)
        let pages = chapter.firstPage...max(chapter.firstPage, chapter.lastPage)
        var steps: [RulePdfDerivedStep] = []
        func add(_ paragraph: Int, _ step: RuleStep) {
            steps.append(RulePdfDerivedStep(paragraph: paragraph, title: title(of: step), step: step))
        }

        // What every level gives.
        let gains = gainsFound(in: text)
        for gain in gains {
            add(gain.index, RuleStep(kind: .add, options: [gain.name], amount: gain.amount))
            if gain.isTalent { facts.talentPoints = gain.name }
        }

        // What points buy, by class.
        let grid = costGrid(in: chapter)
        if let grid {
            let properties = facts.spreads.last ?? []
            let known = facts.spreads.flatMap { $0 } + facts.formulas + gains.map(\.name)
            func fullName(_ short: String) -> String {
                if let exact = known.first(where: { $0.caseInsensitiveCompare(short) == .orderedSame }) { return exact }
                let found = RuleTableText.resolve(short, among: properties) ?? RuleTableText.resolve(short, among: known)
                return found.flatMap { found in known.first { $0.lowercased() == found } } ?? short
            }
            let points = gains.first { $0.name.caseInsensitiveCompare(grid.points) == .orderedSame }?.name ?? grid.points
            let limit = maximumValue(in: text)
            let limitBonuses = near(tables, pages: pages).flatMap { number in
                tables[number].rows.compactMap { limitBonus(of: $0) }
            }
            for row in grid.rows {
                var condition: [RuleStepCondition] = []
                var label = row.label
                for choice in facts.choices {
                    if let option = choice.options.first(where: { RuleBonusRow.isSameWord($0, row.label) }) {
                        condition = [RuleStepCondition(name: choice.name, value: option)]
                        label = option
                        break
                    }
                }
                let costs = zip(grid.names, row.costs).map { short, cost -> RuleStepCost in
                    let name = fullName(short)
                    var maximum = 0
                    if let limit, properties.contains(name) {
                        maximum = RuleStepLines.clamped(limit) + limitBonuses.filter { RuleBonusRow.isSameWord($0.option, label) && $0.names.contains(name) }
                            .reduce(0) { $0 + $1.amount }
                    }
                    return RuleStepCost(name: name, cost: cost, maximum: maximum)
                }
                add(grid.index, RuleStep(kind: .spend, name: points, costs: costs, conditions: condition))
            }
        }

        // New talents.
        if let points = facts.talentPoints, let number = talentTable(tables) {
            let index = text.first { $0.text.localizedCaseInsensitiveContains("talent") }?.index ?? 0
            add(index, RuleStep(kind: .choice, name: words.talents, tables: [RuleStepTable(link: tableLink(number))], countFrom: points))
        }

        // New spells.
        if !spells.isEmpty, let sentence = text.first(where: { isNewSpells($0.text) }) {
            let casterConditions = facts.caster.map { [RuleStepCondition(name: $0.name, value: $0.value)] } ?? []
            let spellTables = spells.map { spell in
                RuleStepTable(
                    link: tableLink(spell.table),
                    condition: facts.school.map { RuleStepCondition(name: $0, value: spell.className) }
                )
            }
            let sumsToLevel = text.contains { isLevelSum($0.text) }
            add(sentence.index, RuleStep(
                kind: .choice, name: words.spells, tables: spellTables, sumsToLevel: sumsToLevel, conditions: casterConditions
            ))
        }

        // A hero class from a level on.
        if let heroTable, let found = heroClassLevel(in: text) {
            add(found.index, RuleStep(
                kind: .choice, name: words.heroClass, tables: [RuleStepTable(link: tableLink(heroTable))], isOptional: true,
                fromLevel: found.level
            ))
        }
        return steps
    }

    /// What a new Character starts with of what a level-up counts with: level 1, no experience, none of the points a level
    /// gives that creation does not.
    private static func startValues(
        _ creation: RulePdfChapter, levelUp: RulePdfDerivation, chapters: [RulePdfChapter], words: Words
    ) -> [RulePdfDerivedStep] {
        let given = Set(levelUp.creation.flatMap { $0.step.kind == .add ? $0.step.options : [$0.step.name] })
        var values: [(name: String, value: String)] = []
        let text = chapters.flatMap { $0.paragraphs.map(\.text) }.joined(separator: " ")
        if text.localizedCaseInsensitiveContains(words.level) { values.append((words.level, "1")) }
        if text.contains("(EP)") { values.append(("EP", "0")) }
        if text.contains("(XP)") { values.append(("XP", "0")) }
        for derived in levelUp.levelUp where derived.step.kind == .add {
            for name in derived.step.options where !given.contains(name) { values.append((name, "0")) }
        }
        let paragraph = creation.paragraphs.lastIndex { $0.text.contains("(EP)") || $0.text.contains("(XP)") }
            ?? max(0, creation.paragraphs.count - 1)
        return values.map { value in
            let step = RuleStep(kind: .set, name: value.name, expression: value.value)
            return RulePdfDerivedStep(paragraph: paragraph, title: value.name, step: step)
        }
    }

    // MARK: - The text of a chapter

    /// The paragraphs that are rules: examples are left out.
    /// A rule told as "we" that is no example: it hands out points and names neither values nor another number
    /// ("We are now free to distribute 8 points among the six traits.").
    private static func isGeneralRule(_ text: String) -> Bool {
        text.matches(of: #/\d+/#).count == 1 && text.contains(#/\d+\s+(?:Punkte|Punkten|points)\b/#) && enumeration(in: text).isEmpty
    }

    static func ruleText(_ chapter: RulePdfChapter) -> [(index: Int, text: String, isTitle: Bool)] {
        var result: [(Int, String, Bool)] = []
        var isExample = false
        for (index, paragraph) in chapter.paragraphs.enumerated() {
            let text = paragraph.text.replacing("\n", with: " ")
            if text.hasPrefix("Beispiel") || text.hasPrefix("Example") {
                isExample = text.count < 20
                continue
            }
            if isExample {
                isExample = false
                if !paragraph.isTitle { continue }
            }
            if text.contains(#/\b(?:[Ww]ir|[Uu]nser|[Uu]nsere[rnms]?|[Ww]e|[Oo]ur)\b/#), !isGeneralRule(text) { continue }
            result.append((index, text, paragraph.isTitle))
        }
        return result
    }

    /// The first paragraph, titles first, that has the word.
    private static func paragraph(naming name: String, in chapter: RulePdfChapter) -> Int? {
        let found = { (paragraph: RulePdfParagraph) in RulePdfStepWriter.isNamed(name, in: paragraph.text) }
        return chapter.paragraphs.firstIndex { $0.isTitle && found($0) } ?? chapter.paragraphs.firstIndex(where: found)
    }

    /// The paragraph where the rows of a Table stand (the value of its first row), else the one that names it.
    private static func paragraph(showing table: RulePdfTableContent, in chapter: RulePdfChapter) -> Int {
        if let row = table.rows.first, let value = row.content.split(separator: ":").last?.trimmingCharacters(in: .whitespaces),
           value.count > 3, let index = chapter.paragraphs.firstIndex(where: { $0.text.contains(value) }) {
            return index
        }
        return paragraph(naming: table.name, in: chapter) ?? 0
    }

    /// The word of the chapter a short form ("Zauberw.") stands for; `name` itself when it is none.
    private static func expanded(_ name: String, in chapter: RulePdfChapter) -> String {
        guard name.hasSuffix(".") else { return name }
        let stem = String(name.dropLast()).lowercased()
        let found = chapter.paragraphs.flatMap { $0.text.split { !$0.isLetter }.map(String.init) }
            .filter { $0.count > stem.count && $0.lowercased().hasPrefix(stem) }
        guard let word = found.min(by: { $0.count < $1.count }) else { return name }
        return word == word.uppercased() ? word.capitalized : word
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { seen.insert($0.lowercased()).inserted }
    }

    // MARK: - Tables

    static func isFormulaTable(_ table: RulePdfTableContent) -> Bool {
        guard table.rows.count > 1 else { return false }
        if table.rows.allSatisfy({ $0.content.hasPrefix("=") }) { return true }
        // Without "=": sums of short value names, most of them of two. "MW+2" alone is a bonus, not a formula.
        let sums = table.rows.allSatisfy { $0.content.prefixMatch(of: #/\p{Lu}{2,4}(?:\/\d)?\s?[+\-–]\s?(?:\p{Lu}{1,4}\b|\d{1,2})/#) != nil }
        return sums && table.rows.count { $0.content.prefixMatch(of: #/\p{Lu}{2,4}(?:\/\d)?\s?[+\-–]\s?\p{Lu}{2,4}/#) != nil } * 2 > table.rows.count
    }

    /// A short list of options, such as peoples or classes.
    static func isOptionTable(_ table: RulePdfTableContent) -> Bool {
        (2...12).contains(table.rows.count) && !isFormulaTable(table)
            && !table.name.localizedCaseInsensitiveContains("talent")
            && table.rows.allSatisfy { row in
                !row.name.isEmpty && row.name.count <= 30 && row.name.split(separator: " ").count <= 3
                    && row.name.first?.isNumber == false
                    && !row.name.hasPrefix("Für ") && !row.name.hasPrefix("For ")
            }
    }

    /// The Table of talents: the one whose rows say who may take them, else one named after talents.
    static func talentTable(_ tables: [RulePdfTableContent]) -> Int? {
        let described = tables.indices.filter { number in
            let rows = tables[number].rows
            guard rows.count >= 5 else { return false }
            let restricted = rows.count { row in
                !RuleTableText.requirements(in: row.content.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                    .filter { $0.name.count <= 4 }.isEmpty
                    || row.name.contains(#/\d+\s*\(\s*[IVX]+\s*\)$/#)
            }
            return restricted * 2 > rows.count
        }
        // Spells say who may take them too: a Table named after talents goes before a larger one.
        let named = described.filter { tables[$0].name.localizedCaseInsensitiveContains("talent") }
        if let largest = (named.isEmpty ? described : named).max(by: { tables[$0].rows.count < tables[$1].rows.count }) { return largest }
        return tables.indices.filter { number in
            let name = tables[number].name.lowercased()
            return (name.contains("talent") || name.contains("feat")) && tables[number].rows.count >= 5
        }
        .max { tables[$0].rows.count < tables[$1].rows.count }
    }

    private static func near(_ tables: [RulePdfTableContent], pages: ClosedRange<Int>) -> [Int] {
        tables.indices.filter { pages.contains(tables[$0].page) }
    }

    /// "Bonus auf Grundwert 12: Stärke und Härte +1": what a class adds to the highest value.
    private static func limitBonus(of row: RulePdfTableContent.Row) -> (option: String, names: [String], amount: Int)? {
        let text = row.content.split(separator: ":").last.map(String.init) ?? row.content
        guard let match = text.wholeMatch(of: #/\s*(.+?)\s*\+\s*(\d+)\.?\s*/#), let amount = Int(match.2),
              amount <= RuleStepLines.largestNumber,
              String(match.1).contains(#/\s(?:und|and)\s/#) else { return nil }
        let names = String(match.1).replacing(#/\s+(?:und|and)\s+/#, with: ",").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return (row.name, names, amount)
    }

    /// The bonuses and abilities a Table gives for each option of a choice that are no "+1" bonus.
    private static func abilitySteps(
        _ table: RulePdfTableContent, number: Int, choices: [(name: String, options: [String])], chapter: RulePdfChapter,
        gains: [Gain]
    ) -> [RulePdfDerivedStep] {
        guard RuleBonusRow.rows(of: table.rows.map { ($0.name, $0.content) }) == nil, !isFormulaTable(table),
              let choice = choices.first(where: { $0.name.caseInsensitiveCompare(table.name) == .orderedSame }) else { return [] }
        let rows = table.rows.compactMap { row -> (option: String, label: String, value: String)? in
            guard let colon = row.content.firstIndex(of: ":"),
                  let option = choice.options.first(where: { RuleBonusRow.isSameWord($0, row.name) }) else { return nil }
            let label = String(row.content[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(row.content[row.content.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            return label.isEmpty || value.isEmpty || label.split(separator: " ").count > 2 ? nil : (option, label, value)
        }
        guard rows.count == table.rows.count, let label = rows.first?.label, rows.allSatisfy({ $0.label == label }) else { return [] }
        let paragraph = paragraph(showing: table, in: chapter)
        return rows.map { row in
            let condition = [RuleStepCondition(name: choice.name, value: row.option)]
            var step = RuleStep(kind: .set, name: label, expression: row.value, conditions: condition)
            // "1 Talentpunkt": a point, not an ability.
            if let match = row.value.wholeMatch(of: #/(\d+)\s+(\p{L}+?(?:[Pp]unkte?n?|[Pp]oints?))/#), let amount = Int(match.1),
               let gain = gains.first(where: { $0.word.lowercased().hasPrefix(String(match.2).lowercased().prefix(6)) }) {
                step = RuleStep(kind: .add, options: [gain.name], amount: amount, conditions: condition)
            }
            return RulePdfDerivedStep(paragraph: paragraph, title: title(of: step), step: step)
        }
    }

    // MARK: - Sentences

    /// The sentences that hand out a number of points ("20 Punkte verteilt").
    private static func pointSentences(in text: [(index: Int, text: String, isTitle: Bool)]) -> [(index: Int, text: String, points: Int)] {
        text.enumerated().compactMap { place, item in
            guard let match = item.text.firstMatch(of: #/(\d{1,3})\s+(?:Punkte|Punkten|points|แต้ม)\b/#), let points = Int(match.1)
            else { return nil }
            let around = text[place..<min(text.count, place + 3)].map(\.text).joined(separator: " ")
            guard around.contains(#/(?i)verteil|spread|distribut|allocate|split|auf die|among|แจก/#) else { return nil }
            return (item.index, item.text, points)
        }
    }

    /// The names of the first enumeration of a sentence ("Körper, Agilität und Geist").
    static func enumeration(in text: String) -> [String] {
        guard let match = text.firstMatch(
            of: #/\p{Lu}[\p{L}]+(?:,\s*\p{Lu}[\p{L}]+)*\s+(?:und|and|or|oder)\s+\p{Lu}[\p{L}]+/#
        ) else { return [] }
        return String(match.0).replacing(#/\s+(?:und|and|or|oder)\s+/#, with: ",").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The highest value a sentence near `index` allows ("kein Wert über 8").
    private static func maximum(near index: Int, in text: [(index: Int, text: String, isTitle: Bool)]) -> Int? {
        for item in text where item.index >= index && item.index <= index + 3 {
            if let match = item.text.firstMatch(
                of: #/(?i)(?:über|höher als|above|higher than|more than|maximum of|höchstens)\s+(?:einen\s+Wert\s+von\s+)?(\d{1,3})/#
            ) {
                return Int(match.1)
            }
        }
        return nil
    }

    /// "Werte von 4 bis 8" of a sentence that names the values.
    private static func minimum(of names: [String], maximum: Int, in book: [RulePdfParagraph]) -> Int? {
        for paragraph in book {
            let text = paragraph.text.replacing("\n", with: " ")
            guard names.allSatisfy({ text.contains($0) }),
                  let match = text.firstMatch(of: #/(?:von|from)\s+(\d{1,3})\s+(?:bis|to)\s+(\d{1,3})/#),
                  let low = Int(match.1), let high = Int(match.2), high == maximum, low <= high else { continue }
            return low
        }
        return nil
    }

    struct Gain: Equatable {
        var index: Int
        var name: String
        var word: String
        var amount: Int
        var isTalent: Bool
    }

    private static let minimumBareFormulas = 3

    private static let numberWords = [
        "einen": 1, "eine": 1, "ein": 1, "zwei": 2, "drei": 3, "vier": 4, "one": 1, "two": 2, "three": 3, "four": 4, "a": 1, "an": 1,
    ]

    /// Points a sentence hands out: "zwei Lernpunkte (LP) und 1 Talentpunkt (TP)". Each name once.
    static func gainsFound(in text: [(index: Int, text: String, isTitle: Bool)]) -> [Gain] {
        var gains: [Gain] = []
        for item in text where item.text.contains(#/(?i)erhält|erhalten|bekommt|verfügt|gain|gets|receive|ได้รับ/#) {
            let pattern = #/\b(\d{1,2}|einen|eine|ein|zwei|drei|vier|one|two|three|four|a|an)\s+((?:weiteren\s+|\p{Lu}\p{L}+\s+)?[\p{L}-]*(?:[Pp]unkte?n?|[Pp]oints?))\s*\((\p{Lu}{1,4})\)/#
            for match in item.text.matches(of: pattern) {
                let number = String(match.1)
                let word = String(match.2)
                let name = String(match.3)
                guard let amount = Int(number) ?? numberWords[number.lowercased()], !gains.contains(where: { $0.name == name })
                else { continue }
                let isTalent = word.localizedCaseInsensitiveContains("talent") || word.localizedCaseInsensitiveContains("feat")
                gains.append(Gain(index: item.index, name: name, word: word, amount: amount, isTalent: isTalent))
            }
        }
        return gains
    }

    private static func money(in text: [(index: Int, text: String, isTitle: Bool)]) -> (index: Int, name: String, amount: Int)? {
        for item in text {
            if let match = item.text.firstMatch(
                of: #/(\d{1,4})\s+(?:Goldmünzen|Goldstücke|[Gg]old [Cc]oins|[Gg]old [Pp]ieces)\s*\((\p{Lu}{1,3})\)/#
            ), let amount = Int(match.1) {
                return (item.index, String(match.2), amount)
            }
        }
        return nil
    }

    /// The class of the choices that a sentence about learning spells names ("Zauberwirker erlernen nun einen Zauberspruch").
    private static func caster(
        in text: [(index: Int, text: String, isTitle: Bool)], choices: [(name: String, options: [String])]
    ) -> (name: String, value: String)? {
        for item in text where isSpellSentence(item.text) {
            for choice in choices {
                if let option = choice.options.first(where: { item.text.localizedCaseInsensitiveContains($0) }) {
                    return (choice.name, option)
                }
            }
        }
        return nil
    }

    private static func isSpellSentence(_ text: String) -> Bool {
        text.contains(#/(?i)zauber(spr|s\b|\b)|spell|คาถา/#) && text.contains(#/(?i)lern|learn|เรียน/#)
    }

    private static func isFirstSpell(_ text: String) -> Bool {
        isSpellSentence(text) && text.contains(#/(?i)(einen|ein|one|a|1)\s+(zauberspruch|zauber|spell)/#)
    }

    private static func isNewSpells(_ text: String) -> Bool {
        text.contains(#/(?i)zauber|spell|คาถา/#) && text.contains(#/(?i)lern|learn|เรียน/#)
            && text.contains(#/(?i)stufe|level|เลเวล/#)
    }

    private static func isLevelSum(_ text: String) -> Bool {
        text.contains(#/(?i)stufensumme|sum of (their |the )?levels|levels add up|combined levels/#)
    }

    /// The level a sentence about hero classes names ("Ab der 10. Stufe … Heldenklasse").
    private static func heroClassLevel(in text: [(index: Int, text: String, isTitle: Bool)]) -> (index: Int, level: Int)? {
        for item in text where item.text.contains(#/(?i)heldenklasse|hero class|heroic class|prestige class|คลาสวีรชน/#) {
            if let match = item.text.firstMatch(of: #/(?i)(\d{1,2})\s*\.?\s*(?:stufe|level)|level\s+(\d{1,2})/#),
               let level = Int(match.1 ?? match.2 ?? "") {
                return (item.index, level)
            }
        }
        return nil
    }

    /// The highest value the chapter allows: "Der maximal erreichbare Grundwert in jeder Eigenschaft beträgt 12".
    private static func maximumValue(in text: [(index: Int, text: String, isTitle: Bool)]) -> Int? {
        for item in text {
            if let match = item.text.firstMatch(of: #/(?i)(?:maximal|maximum)[^.0-9]{0,80}?(?:beträgt|is|of)\s+(\d{1,3})/#) {
                return Int(match.1)
            }
        }
        return nil
    }

    // MARK: - Costs

    struct CostGrid: Equatable {
        var index: Int
        /// The name of the points ("LP").
        var points: String
        var names: [String]
        var rows: [(label: String, costs: [Int])]

        static func == (left: Self, right: Self) -> Bool {
            left.index == right.index && left.points == right.points && left.names == right.names
                && left.rows.elementsEqual(right.rows) { $0 == $1 }
        }
    }

    /// A grid of costs: a heading of points and short value names ("LP-KOSTEN ST HÄ … TP") followed by rows of a class and
    /// as many numbers. A book may head the first column "CLASS" and name the points and the cost in the text above it.
    static func costGrid(in chapter: RulePdfChapter) -> CostGrid? {
        for (index, paragraph) in chapter.paragraphs.enumerated() {
            let tokens = paragraph.text.split(separator: " ").map(String.init)
            guard tokens.count > 3, let head = tokens.first else { continue }
            let names = Array(tokens.dropFirst())
            guard names.allSatisfy({ $0.count <= 4 && $0 == $0.uppercased() }) else { continue }
            let points: String
            if head.localizedCaseInsensitiveContains("kost") || head.localizedCaseInsensitiveContains("cost") {
                points = head.split(separator: "-").first.map(String.init) ?? head
            } else if let named = pointsBought(above: index, in: chapter), head.caseInsensitiveCompare("class") == .orderedSame
                        || head.caseInsensitiveCompare("klasse") == .orderedSame {
                points = named
            } else {
                continue
            }
            let body = chapter.paragraphs[(index + 1)...].prefix(3).map(\.text).joined(separator: " ")
                .replacing("\n", with: " ")
            var rows: [(label: String, costs: [Int])] = []
            for match in body.matches(of: #/(\p{Lu}\p{L}+\.?)((?:\s+\d{1,2})+)/#) {
                let costs = String(match.2).split(separator: " ").compactMap { Int($0) }
                if costs.count == names.count { rows.append((String(match.1), costs)) }
            }
            if !rows.isEmpty { return CostGrid(index: index, points: points, names: names, rows: rows) }
        }
        return nil
    }

    /// The short name of the points ("PP") when the paragraphs above `index` say what they cost.
    private static func pointsBought(above index: Int, in chapter: RulePdfChapter) -> String? {
        let above = chapter.paragraphs[max(0, index - 3)..<index].map(\.text).joined(separator: " ")
        guard above.localizedCaseInsensitiveContains("cost") || above.localizedCaseInsensitiveContains("kost"),
              let match = above.firstMatch(of: #/(?:[Pp]oints?|[Pp]unkte?n?)\s*\((\p{Lu}{1,4})\)/#) else { return nil }
        return String(match.1)
    }

    // MARK: - Formulas

    /// "Hit Points BOD+CO+10": formulas of short value names written without a "=", one after the other.
    static func bareFormulas(in text: String) -> [(name: String, expression: String)] {
        text.matches(of: #/((?:\p{Lu}\p{Ll}+ ){1,3})(\p{Lu}{2,4}(?:\/\d)?(?:\s?[+\-–]\s?(?:\p{Lu}{1,4}|\d{1,2}))+)/#).compactMap { match in
            expression(of: String(match.2)).map { (String(match.1).trimmingCharacters(in: .whitespaces), $0) }
        }
    }

    /// The calculation at the start of `text` ("= KÖR + HÄ + 10"): names, numbers and signs, until words go on.
    static func expression(of text: String) -> String? {
        var rest = Substring(text).drop { $0 == "=" || $0.isWhitespace }
        var tokens: [String] = []
        var expectsOperand = true
        while !rest.isEmpty {
            rest = rest.drop(while: \.isWhitespace)
            if expectsOperand {
                guard let match = rest.prefixMatch(of: #/\(*(?:\d+(?:[.,]\d+)?|\p{Lu}[\p{L}]*)(?:\/\d+)?\)*/#) else { break }
                tokens.append(String(match.0))
                rest = rest[match.range.upperBound...]
                expectsOperand = false
            } else {
                guard let match = rest.prefixMatch(of: #/[+\-–−*\/×]/#) else { break }
                tokens.append(String(match.0))
                rest = rest[match.range.upperBound...]
                expectsOperand = true
            }
        }
        if expectsOperand { tokens = Array(tokens.dropLast()) }
        return tokens.isEmpty ? nil : tokens.joined(separator: " ")
    }

    /// "Name = …" in running text, one after the other.
    static func formulaLines(in text: String) -> [(name: String, expression: String)] {
        let matches = text.matches(of: #/(\p{Lu}\p{L}+)\s*=\s*/#)
        return matches.compactMap { match in
            guard let expression = expression(of: String(text[match.range.upperBound...])) else { return nil }
            return (String(match.1), expression)
        }
    }

    // MARK: - Lists from the text

    /// The spells of each class with their levels, from boxes titled like "SPRÜCHE DER HEILER".
    static func spellLists(in book: [RulePdfParagraph], words: Words) -> [(className: String, list: RulePdfTableContent)] {
        var lists: [(className: String, page: Int, entries: [(name: String, level: Int)])] = []
        var current: Int?
        var level = 1
        var boxPage = 0
        var isLevelBox = false
        /// The lines of one level, joined where a line breaks inside a name.
        var lines = ""
        func finish() {
            defer { lines = "" }
            guard let place = current else { return }
            for name in spellNames(in: lines) {
                if let known = lists[place].entries.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    lists[place].entries[known].level = min(lists[place].entries[known].level, level)
                } else {
                    lists[place].entries.append((name, level))
                }
            }
        }
        for paragraph in book {
            let text = paragraph.text.replacing("\n", with: " ")
            if let title = spellTitle(text) {
                finish()
                if let place = lists.firstIndex(where: { RuleBonusRow.isSameWord($0.className, title.className) }) {
                    current = place
                } else {
                    lists.append((title.className, paragraph.page, []))
                    current = lists.count - 1
                }
                level = title.level ?? 1
                isLevelBox = title.level != nil
                boxPage = paragraph.page
                continue
            }
            guard current != nil else { continue }
            guard paragraph.page == boxPage, !text.hasPrefix("Beispiel"), !text.hasPrefix("Example") else {
                finish()
                current = nil
                continue
            }
            if paragraph.isTitle {
                let numbers = text.matches(of: #/\d+/#).compactMap { Int($0.0) }
                if text.contains(#/(?i)stufe|level|เลเวล/#), let number = numbers.last {
                    finish()
                    level = number
                } else if isLevelBox {
                    finish()
                    current = nil
                }
                continue
            }
            if !lines.isEmpty, !continuesName(lines, with: text) {
                finish()
            }
            lines += lines.isEmpty ? text : " " + text
        }
        finish()
        let classNames = lists.map(\.className)
        return lists.compactMap { list in
            // Words of the text beside a box are no spells: a class, "Zauber", a phrase that ends in an article.
            let spells = list.entries.filter { entry in
                !classNames.contains { RuleBonusRow.isSameWord($0, entry.name) && !entry.name.contains(" ") }
                    && entry.name.wholeMatch(of: #/(?i)zauber|spell|คาถา/#) == nil
                    && entry.name.firstMatch(of: #/(?i)\s(?:der|die|das|den|dem|des|the|of|a)$/#) == nil
            }
            // "Magie" alone is what a line break left of "Magie entdecken" of the same level.
            let entries = spells.filter { entry in
                entry.name.contains(" ") || !spells.contains { other in
                    other.level == entry.level && other.name != entry.name
                        && (other.name.hasPrefix(entry.name + " ") || other.name.hasSuffix(" " + entry.name))
                }
            }
            guard entries.count >= 3 else { return nil }
            return (list.className, RulePdfTableContent(
                name: "\(words.spells) \(list.className)", page: list.page,
                rows: entries.sorted { $0.level < $1.level }
                    .map { RulePdfTableContent.Row(name: $0.name, content: "\(words.level) \($0.level)") }
            ))
        }
    }

    /// The hero classes of each class from the book's overview: "Krieger:" followed by the names of its hero classes.
    static func heroClassOverview(in book: [RulePdfParagraph], level: Int, words: Words) -> RulePdfTableContent? {
        var entries: [RulePdfTableContent.Row] = []
        var page = 1
        var isOverview = false
        var className: String?
        for paragraph in book {
            let text = paragraph.text.replacing("\n", with: " ").trimmingCharacters(in: .whitespaces)
            if paragraph.isTitle {
                if text.contains(#/(?i)heldenklasse|hero class|heroic class|prestige class/#) {
                    isOverview = true
                } else {
                    if entries.count > 2 { break }
                    isOverview = false
                }
                className = nil
                continue
            }
            guard isOverview else { continue }
            if let match = text.wholeMatch(of: #/(\p{Lu}\p{L}+):/#) {
                className = String(match.1)
                continue
            }
            let names = text.split(separator: " ").map(String.init)
            guard let className, !names.isEmpty, names.allSatisfy({ $0.first?.isUppercase == true && $0.allSatisfy(\.isLetter) })
            else {
                className = nil
                continue
            }
            if entries.isEmpty { page = paragraph.page }
            entries += names.map { RulePdfTableContent.Row(name: $0, content: "\(className) \(level)") }
        }
        return entries.count > 2 ? RulePdfTableContent(name: words.heroClass, page: page, rows: entries) : nil
    }

    private static func spellTitle(_ text: String) -> (className: String, level: Int?)? {
        let className: Substring
        var level: Int?
        if let match = text.wholeMatch(of: #/(?i)\s*(?:zauber)?spr(?:ü|Ü)che\s+der\s+(\p{L}+)\s*:?/#) {
            className = match.1
        } else if let match = text.wholeMatch(of: #/(?i)\s*spells\s+of\s+the\s+(\p{L}+)\s*:?/#) {
            className = match.1
        } else if let match = text.wholeMatch(of: #/(?i)\s*(\p{L}{4,}?)spr(?:ü|Ü)che\s+der\s+(\d+)\.\s*stufe\s*:?/#) {
            className = match.1
            level = Int(match.2)
        } else {
            return nil
        }
        var name = String(className).capitalized
        // "Zauberersprüche" is the spells of the "Zauberer".
        if name.hasSuffix("Ers"), level != nil { name = String(name.dropLast()) }
        return (name, level)
    }

    /// Whether a line of a list ends in the middle of a name the next line goes on with: "…, Heilende" and "Aura, …".
    private static func continuesName(_ lines: String, with next: String) -> Bool {
        let parts = lines.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let isList = parts.allSatisfy { part in
            part.first?.isUppercase == true && part.split(separator: " ").count <= 3
        }
        guard isList, let last = parts.last, !last.contains(" ") else { return false }
        // One word on each side: a longer name at the start of the next line is a name of its own.
        let first = next.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return !first.contains(" ")
    }

    private static func spellNames(in text: String) -> [String] {
        // A label ("Preis:") ends the list; the word before it is its label.
        var list = text
        if let colon = list.firstIndex(of: ":") {
            list = String(list[..<colon].split(separator: " ").dropLast().joined(separator: " "))
        }
        return list.split(separator: ",").compactMap { part in
            var name = String(part).replacing(#/^[\d\s]+/#, with: "").replacing(#/\/\s+/#, with: "/")
                .trimmingCharacters(in: .whitespaces)
            // "entdecken/ Duftnote": the end of the name before, in front of this one.
            if name.first?.isLowercase == true, let slash = name.firstIndex(of: "/") {
                name = String(name[name.index(after: slash)...])
            }
            guard let first = name.first, first.isUppercase, !name.contains("."), !name.contains(where: \.isNumber),
                  name.split(separator: " ").count <= 3 else { return nil }
            return name
        }
    }

    /// The hero classes with the class and level they need: a title, then "Krieger der Stufe 10+".
    static func heroClassList(in book: [RulePdfParagraph], words: Words) -> RulePdfTableContent? {
        var entries: [RulePdfTableContent.Row] = []
        var title = ""
        var page = 1
        for paragraph in book {
            let text = paragraph.text.replacing("\n", with: " ")
            if paragraph.isTitle {
                if !text.contains(#/(?i)voraussetzung|requirement|talente|talents/#), text.split(separator: " ").count <= 2 {
                    title = text
                }
                continue
            }
            guard !title.isEmpty, let match = text.firstMatch(
                of: #/(?:^|:\s*)(\p{Lu}\p{L}+)\s+(?:der\s+Stufe|of\s+level|level)\s+(\d{1,2})\s*\+/#
            ) else { continue }
            let name = title.capitalized
            if !entries.contains(where: { $0.name == name }) {
                if entries.isEmpty { page = paragraph.page }
                entries.append(RulePdfTableContent.Row(name: name, content: "\(match.1) \(match.2)"))
            }
            title = ""
        }
        return entries.count > 1 ? RulePdfTableContent(name: words.heroClass, page: page, rows: entries) : nil
    }

    // MARK: - Titles

    /// A short name of a step, made of its values.
    public static func title(of step: RuleStep) -> String {
        let condition = step.conditions.map(\.value).joined(separator: ", ")
        let base: String
        switch step.kind {
        case .choice, .take, .formula, .set: base = step.name
        case .spread: base = "\(step.amount): \(step.options.joined(separator: ", "))"
        case .pool: base = String(step.amount)
        case .add: base = "\(step.amount > 0 ? "+" : "")\(step.amount) \(step.options.joined(separator: ", "))"
        case .spend: base = step.name
        case .write: base = step.name
        case .blueprint, .group, .listEntry: base = ""
        }
        return condition.isEmpty ? base : "\(base) (\(condition))"
    }
}

#endif
