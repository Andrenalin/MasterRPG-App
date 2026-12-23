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

        var id: String { name.lowercased() }
    }

    var fields: [Field]

    /// - Parameter tables: the rows of the Tables by a link to them; a point pool's values are named by its rows.
    init(actions: [CharacterRuleAction], tables: [String: [CharacterRuleRun.Row]] = [:]) {
        let pools = CharacterRuleRun(actions: [], tables: tables)
        var fields: [Field] = []
        var places: [String: Int] = [:]
        var formulas: [(name: String, expression: String)] = []

        func add(_ name: String, _ type: ValueEntryModel.ValueType) {
            if let place = places[name.lowercased()] {
                // A name that is chosen or set as words somewhere is words.
                if type == .text { fields[place].type = .text }
                return
            }
            places[name.lowercased()] = fields.count
            fields.append(Field(name: name, type: type))
        }

        for action in actions {
            switch action.kind {
            case let .pick(name, _), let .choose(name, _, _), let .take(name, _): add(name, .text)
            case let .spread(_, names, _, _), let .add(_, names): names.forEach { add($0, .number) }
            case let .pool(_, table): pools.poolEntries(ofTable: table).forEach { add($0.name, .number) }
            case let .set(name, value): add(name, Int(value) == nil ? .text : .number)
            case let .formula(name, expression):
                if !formulas.contains(where: { $0.name.lowercased() == name.lowercased() }) { formulas.append((name, expression)) }
            case .blueprint: break
            }
        }
        // A book's formulas write the short forms of the names ("KÖR" for "Körper").
        let calculated = Set(formulas.map { $0.name.lowercased() })
        let used = formulas.flatMap { Self.names(in: $0.expression) }
        let fullNames = Self.fullNames(of: used.filter { !calculated.contains($0.lowercased()) && places[$0.lowercased()] == nil },
                                       among: fields.filter { $0.type == .number }.map(\.name))
        // What only a formula names (an armor value, a weapon bonus) is a number that starts at 0.
        for name in used where !calculated.contains(name.lowercased()) && fullNames[name.lowercased()] == nil {
            add(name, .number)
        }
        for formula in formulas where places[formula.name.lowercased()] == nil {
            places[formula.name.lowercased()] = fields.count
            let expression = Self.replacingNames(in: Self.cleaned(formula.expression)) { fullNames[$0.lowercased()] ?? $0 }
            fields.append(Field(name: formula.name, type: .number, expression: expression))
        }
        self.fields = fields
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

    /// The value of every field for the values of a run: a calculated one is calculated from the others. A value nothing
    /// gave is 0 for a number and empty for words.
    @MainActor
    func values(from values: [String: String]) -> [String: String] {
        let expressions = Dictionary(fields.compactMap { field in field.expression.map { (field.id, $0) } }, uniquingKeysWith: { first, _ in first })
        var result: [String: String] = [:]

        func number(_ id: String, depth: Int) -> String {
            guard let expression = expressions[id], depth < RecursionLimits.maxValueLinkDepth else { return values[id] ?? "0" }
            var text = expression
            // The longest name first, so a name inside another one is left alone.
            for name in Self.names(in: expression).sorted(by: { $0.count > $1.count }) {
                text = text.replacing(name, with: number(name.lowercased(), depth: depth + 1))
            }
            return Calculator.calculate(text).map { String(ValueEntryModel.truncatedInt($0)) } ?? "?"
        }

        for field in fields {
            result[field.id] = field.expression != nil
                ? number(field.id, depth: 0)
                : values[field.id] ?? (field.type == .text ? "" : "0")
        }
        return result
    }

    /// A blueprint Character named `name` with these entries: numbers at 0, words empty, formulas linking their entries.
    @MainActor
    func blueprint(named name: String) -> ValueModel {
        let entries = fields.map { field in
            ValueEntryModel(id: UUID(), name: field.name, type: field.type, value: field.type == .text ? "" : "0")
        }
        let model = ValueModel(id: UUID(), name: name, entries: entries)
        for (index, field) in fields.enumerated() {
            guard let expression = field.expression else { continue }
            model.entries[index].value = Self.linked(expression, in: model)
        }
        return model
    }

    /// `expression` with each name of an entry of `model` written as a link to that entry, which is how a value calculates.
    @MainActor
    static func linked(_ expression: String, in model: ValueModel) -> String {
        var text = expression
        var links: [String: String] = [:]
        // Longest first, over placeholders, so no name is replaced inside a link already written.
        for (number, name) in Set(names(in: expression)).sorted(by: { $0.count > $1.count }).enumerated() {
            guard let target = model.entries.first(where: { $0.name.lowercased() == name.lowercased() }) else { continue }
            let placeholder = "\u{1}\(number)\u{1}"
            text = text.replacing(name, with: placeholder)
            links[placeholder] = model.url(linkNumber: 0, entryId: target.id)
        }
        for (placeholder, link) in links {
            text = text.replacing(placeholder, with: link)
        }
        return text
    }
}

#endif
