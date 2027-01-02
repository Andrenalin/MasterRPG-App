// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// The entries a Character of a creation Rule has, from its actions: what the blueprint is built from and what the preview
/// shows. The formulas are value links between the entries, so a copy of the blueprint calculates them itself.
struct CharacterRuleSheet: Equatable {
    struct Field: Equatable, Identifiable {
        var name: String
        var type: ValueEntryModel.ValueType
        /// For a calculated value, the names and numbers it is made of.
        var expression: String?
        /// Made by a sub-step for one chosen entry: this Character has it, the blueprint does not.
        var isPerEntry = false
        /// What the blueprint holds here, a number without its dice and modifiers: the value when the steps give none.
        var start: String?
        /// The name as a new entry writes it, as a link to its Table entry.
        var link: String?
        /// The group of the Character that holds a new entry of this value, when it has one by this name.
        var group: String?
        /// A `write` step gives it: it is added whatever its value is.
        var isWritten = false
        /// The die a new entry is rolled with; empty for none.
        var dice = ""

        var id: String { name.lowercased() }
    }

    var fields: [Field]
    /// The groups the `write` steps fill, which the Character has.
    var groups: [String] = []

    /// The fields of steps as they run (see `CharacterRuleRun.items`).
    /// - Parameter tables: the rows of the Tables by a link to them; a point pool's values are named by its rows.
    init(items: [CharacterRuleRun.Item], tables: [String: [CharacterRuleRun.Row]] = [:]) {
        self.init(steps: items.map { ($0.action.step, $0.entry != nil) }, tables: tables)
    }

    /// The fields of steps with the sub-steps left out, which depend on what a run chooses.
    init(actions: [CharacterRuleAction], tables: [String: [CharacterRuleRun.Row]] = [:]) {
        self.init(steps: actions.map { ($0.step, false) }, tables: tables)
    }

    private init(steps: [(step: RuleStep, isPerEntry: Bool)], tables: [String: [CharacterRuleRun.Row]]) {
        // Only the Tables are looked up here: a whole run would read every row of them first.
        let byKey = Dictionary(
            tables.map { (CharacterRuleTable.key(of: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first }
        )
        func rows(_ link: String) -> [CharacterRuleRun.Row] { byKey[CharacterRuleTable.key(of: link)] ?? [] }
        var fields: [Field] = []
        var places: [String: Int] = [:]
        var formulas: [(name: String, expression: String, isPerEntry: Bool)] = []

        func add(_ name: String, _ type: ValueEntryModel.ValueType, _ isPerEntry: Bool) {
            // The level is the Character's own, never an entry of it.
            guard !name.isEmpty, !CharacterLevelLink.isName(name) else { return }
            if let place = places[name.lowercased()] {
                // A name that is chosen or set as words somewhere is words.
                if type == .text { fields[place].type = .text }
                if !isPerEntry { fields[place].isPerEntry = false }
                return
            }
            places[name.lowercased()] = fields.count
            fields.append(Field(name: name, type: type, isPerEntry: isPerEntry))
        }

        for (step, isPerEntry) in steps {
            switch step.kind {
            case .choice, .take:
                // Entries that are values of their own have no list; they are added once they are chosen.
                if !(step.kind == .choice && (step.entriesAreValues || step.tables.contains { rows($0.link).first?.listEntry != nil })) {
                    add(step.name, .text, isPerEntry)
                }
                add(step.countFrom, .number, isPerEntry)
            case .spread, .add: step.options.forEach { add($0, .number, isPerEntry) }
            case .pool:
                for table in step.tables {
                    CharacterRuleRun.poolEntries(in: rows(table.link)).forEach { add($0.name, .number, isPerEntry) }
                }
            case .spend:
                add(step.name, .number, isPerEntry)
                step.costs.forEach { add($0.name, .number, isPerEntry) }
            case .set: add(step.name, Int(step.expression) == nil ? .text : .number, isPerEntry)
            case .formula:
                if !step.name.isEmpty, !CharacterLevelLink.isName(step.name),
                   !formulas.contains(where: { $0.name.lowercased() == step.name.lowercased() }) {
                    formulas.append((step.name, step.expression, isPerEntry))
                }
            case .blueprint, .group, .listEntry, .write: break
            }
        }
        // A book's formulas write the short forms of the names ("KÖR" for "Körper").
        let calculated = Set(formulas.map { $0.name.lowercased() })
        let used = formulas.flatMap { Self.names(in: $0.expression) }
        let unknown = used.filter {
            !calculated.contains($0.lowercased()) && places[$0.lowercased()] == nil && !CharacterLevelLink.isName($0)
        }
        let fullNames = Self.fullNames(of: unknown, among: fields.filter { $0.type == .number }.map(\.name))
        // What only a formula names (an armor value, a weapon bonus) is a number that starts at 0.
        for name in used where !calculated.contains(name.lowercased()) && fullNames[name.lowercased()] == nil {
            add(name, .number, false)
        }
        for formula in formulas {
            let expression = Self.replacingNames(in: Self.cleaned(formula.expression)) { fullNames[$0.lowercased()] ?? $0 }
            // A value that points are spent on is calculated all the same; what is bought comes on top (LK).
            if let place = places[formula.name.lowercased()] {
                if fields[place].type == .number { fields[place].expression = expression }
                continue
            }
            places[formula.name.lowercased()] = fields.count
            fields.append(Field(name: formula.name, type: .number, expression: expression, isPerEntry: formula.isPerEntry))
        }
        self.fields = fields
    }

    /// This sheet with a number for each entry that is a value of its own: this Character has it, the blueprint does not.
    func adding(_ entries: [CharacterRuleRun.EntryValue]) -> CharacterRuleSheet {
        var sheet = self
        for entry in entries where !CharacterLevelLink.isName(entry.name) {
            // A value the calculation names and the Character does not have yet is a number of its own.
            let numbers = sheet.fields.filter { $0.type == .number }.map(\.name)
            let used = entry.expression.map(Self.names) ?? []
            let known = Set(sheet.fields.map(\.id))
            let unknown = used.filter { !known.contains($0.lowercased()) && !CharacterLevelLink.isName($0) }
            let fullNames = Self.fullNames(of: unknown, among: numbers)
            for name in unknown where fullNames[name.lowercased()] == nil
                && !sheet.fields.contains(where: { $0.id == name.lowercased() }) {
                sheet.fields.append(Field(name: name, type: .number))
            }
            let expression = entry.expression.map { Self.replacingNames(in: $0) { fullNames[$0.lowercased()] ?? $0 } }
            if let place = sheet.fields.firstIndex(where: { $0.id == entry.name.lowercased() }) {
                sheet.fields[place].link = entry.link
                sheet.fields[place].group = entry.list
                sheet.fields[place].isWritten = entry.isWritten
                sheet.fields[place].dice = entry.dice
                sheet.fields[place].expression = expression ?? sheet.fields[place].expression
                if entry.isText { sheet.fields[place].type = .text }
            } else {
                sheet.fields.append(Field(
                    name: entry.name, type: entry.isText ? .text : .number, expression: expression, isPerEntry: true,
                    link: entry.link, group: entry.list, isWritten: entry.isWritten, dice: entry.dice
                ))
            }
        }
        return sheet
    }

    /// This sheet (a blueprint's) with the fields of `other` (the actions') it lacks: what a line written into the Rule after
    /// the blueprint was made asks for.
    func adding(missingFieldsOf other: CharacterRuleSheet) -> CharacterRuleSheet {
        var sheet = self
        var known = Set(fields.map(\.id))
        sheet.fields += other.fields.filter { known.insert($0.id).inserted }
        return sheet
    }

    /// `expression` with each whole name changed by `change`; signs, numbers and spaces stay.
    static func replacingNames(in expression: String, with change: (String) -> String) -> String {
        var result = ""
        var part = ""
        func flush() {
            let name = part.trimmingCharacters(in: .whitespaces)
            result += name.isEmpty ? part : part.replacing(name, with: change(name))
            part = ""
        }
        for character in expression {
            if "+-*/()".contains(character) {
                flush()
                result.append(character)
            } else {
                part.append(character)
            }
        }
        flush()
        return result
    }

    /// The name each short form stands for: the one of `names` that starts with it, each taken once. The longest short form
    /// first, so "GEI" takes "Geist" and leaves "Geschick" to "GE".
    static func fullNames(of shortForms: [String], among names: [String]) -> [String: String] {
        var result: [String: String] = [:]
        var taken = Set<String>()
        for short in Set(shortForms.map { $0.lowercased() }).sorted(by: { ($0.count, $0) > ($1.count, $1) }) where short.count >= 2 {
            let found = names.filter { $0.count > short.count && $0.lowercased().hasPrefix(short) && !taken.contains($0.lowercased()) }
            guard found.count == 1 else { continue }
            result[short] = found[0]
            taken.insert(found[0].lowercased())
        }
        return result
    }

    /// The signs the calculator reads: a book prints a dash for a minus and × for a product.
    static func cleaned(_ expression: String) -> String {
        expression.replacing("–", with: "-").replacing("−", with: "-").replacing("×", with: "*")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The names an expression uses: what stands between the signs and is no number.
    static func names(in expression: String) -> [String] {
        cleaned(expression).split { "+-*/()".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && Double($0) == nil }
    }

    /// The value of every field for the values of a run: a calculated one is calculated from the others. A value the run
    /// did not give is the blueprint's, else 0 for a number and empty for words.
    /// - Parameter additions: what spreads, bonuses and bought points add to a calculated value.
    @MainActor
    func values(from run: [String: String], additions: [String: Int] = [:]) -> [String: String] {
        var values = run
        for field in fields where (values[field.id] ?? "").isEmpty {
            if let start = field.start { values[field.id] = start }
        }
        let expressions = Dictionary(fields.compactMap { field in field.expression.map { (field.id, $0) } }, uniquingKeysWith: { first, _ in first })
        var result: [String: String] = [:]

        func number(_ id: String, depth: Int) -> String {
            guard let expression = expressions[id], depth < RecursionLimits.maxValueLinkDepth else { return values[id] ?? "0" }
            var text = expression
            // The longest name first, so a name inside another one is left alone.
            for name in Self.names(in: expression).sorted(by: { $0.count > $1.count }) {
                text = text.replacing(name, with: number(name.lowercased(), depth: depth + 1))
            }
            let extra = additions[id] ?? 0
            return Calculator.calculate(text).map { String(ValueEntryModel.truncatedInt($0) + extra) } ?? "?"
        }

        for field in fields {
            result[field.id] = field.expression != nil
                ? number(field.id, depth: 0)
                : values[field.id] ?? (field.type == .text ? "" : "0")
        }
        return result
    }

    /// A blueprint Character named `name` with these entries: numbers at 0, words empty, formulas linking their entries.
    /// - Returns: the Character first, then its groups, each holding the entries of the fields that name it.
    @MainActor
    func blueprint(named name: String) -> [ValueModel] {
        var models = [ValueModel(id: UUID(), name: name)]
        for group in groups {
            CharacterRootModel.addGroup(named: group, id: UUID(), entryId: UUID(), to: &models)
        }
        // What a sub-step made for one entry is that Character's alone.
        let added = fields.filter { !$0.isPerEntry }.map { field in
            let holder = CharacterRootModel.holder(ofGroup: field.group, in: models)
            holder.entries.append(ValueEntryModel(
                id: UUID(), name: field.name, type: field.type, value: field.type == .text ? "" : "0"
            ))
            return (holder: holder, index: holder.entries.count - 1, expression: field.expression)
        }
        // All of them first, so one calculation can name another.
        for item in added {
            guard let expression = item.expression else { continue }
            item.holder.entries[item.index].value = Self.linked(expression, in: models)
        }
        return models
    }

    /// `expression` with each name of an entry of `model` written as a link to that entry, which is how a value calculates.
    @MainActor
    static func linked(_ expression: String, in model: ValueModel) -> String {
        linked(expression, in: [model])
    }

    /// The same for a Character whose entries are spread over its groups: the first model that has the name holds the target.
    @MainActor
    static func linked(_ expression: String, in models: [ValueModel]) -> String {
        var text = expression
        var links: [String: String] = [:]
        // Longest first, over placeholders, so no name is replaced inside a link already written.
        for (number, name) in Set(names(in: expression)).sorted(by: { $0.count > $1.count }).enumerated() {
            var target = models.lazy.compactMap { model in
                model.entries.first { $0.name.withoutLink().lowercased() == name.lowercased() }
                    .map { model.url(linkNumber: 0, entryId: $0.id) }
            }.first
            // The level without an entry of its own is the Character's, the first of `models`.
            if target == nil, CharacterLevelLink.isName(name), let character = models.first {
                target = LinkBuilder.markdown(name: name, module: .value, itemId: character.id, entryId: CharacterLevelLink.entryId)
            }
            guard let target else { continue }
            let placeholder = "\u{1}\(number)\u{1}"
            text = text.replacing(name, with: placeholder)
            links[placeholder] = target
        }
        for (placeholder, link) in links {
            text = text.replacing(placeholder, with: link)
        }
        return text
    }
}

#endif
