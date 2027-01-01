// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// What "New Rules from Table…" saves: a Rule with its value steps for each row, a folder of the Table's name with them,
/// and beside the folder the list Rule that links them all.
public struct CharacterRuleTableImport: Sendable, Equatable {
    public struct Value: Sendable, Equatable {
        public var name: String
        public var value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    public struct Entry: Sendable, Equatable {
        public var name: String
        /// The link to the row of the Table.
        public var tableLink: String?
        /// The checked fields of the row, in the order of the review.
        public var values: [Value]
        public var requirements: [RuleStepRequirement]

        public init(name: String, tableLink: String? = nil, values: [Value] = [], requirements: [RuleStepRequirement] = []) {
            self.name = name
            self.tableLink = tableLink
            self.values = values
            self.requirements = requirements
        }
    }

    /// The name of the Table, which the folder and the list Rule get.
    public var name: String
    /// The list Rule there is of that name; its entries stay and these are added. `nil` for a new one.
    public var listId: UUID?
    public var entries: [Entry]

    public init(name: String, listId: UUID? = nil, entries: [Entry]) {
        self.name = name
        self.listId = listId
        self.entries = entries
    }
}

/// Finds the fields of the rows of a Table. A row like "Zauber, Heiler 10: Preis: 650GM, ZB: +0" has a type, a class and a
/// level in front of the fields it names.
enum CharacterRuleTableScan {
    static let typeId = "#type"
    static let classId = "#class"
    static let levelId = "#level"
    static let rankId = "#rank"

    /// A field the review offers.
    struct Field: Equatable, Identifiable {
        var id: String
        /// The name the value step gets.
        var name: String
        var isOn: Bool
        /// How many rows have it.
        var count = 0
        var example = ""
        /// Added by the user, as the scan did not find it.
        var isOwn = false
        /// What every row gets for a field of the user; empty to look the name up in each row.
        var fixedValue = ""
    }

    /// The fields of all rows: type, class, level and rank first, then those the rows name, in the order they appear. A long
    /// value ("Effekt: …") and a name one row alone has start unchecked, and so does the level where rows name a class.
    static func fields(of rows: [CharacterRuleRun.Row], classes: [CharacterRuleListFill.ClassName]) -> [Field] {
        let found = rows.map { values(of: $0, classes: classes) }
        func field(_ id: String, _ name: String, isOn: Bool) -> Field? {
            let values = found.compactMap { $0[id] }
            guard let first = values.first else { return nil }
            return Field(id: id, name: name, isOn: isOn, count: values.count, example: first)
        }
        let hasClass = found.contains { $0[classId] != nil }
        let header = [
            field(typeId, String(localized: "Type", bundle: .module), isOn: true),
            field(classId, String(localized: "Class", bundle: .module), isOn: true),
            field(levelId, String(localized: "Level", bundle: .module), isOn: !hasClass),
            field(rankId, String(localized: "Rank", bundle: .module), isOn: true)
        ].compactMap(\.self)
        let named = CharacterRuleRowValues.columns(of: [rows.map { CharacterRuleRowValues.values(in: plain($0.content)) }])
            .map { Field(id: $0.id, name: $0.name, isOn: $0.isOn, count: $0.count, example: $0.example) }
        return header + named
    }

    /// What a row says, by field id.
    static func values(of row: CharacterRuleRun.Row, classes: [CharacterRuleListFill.ClassName]) -> [String: String] {
        let content = plain(row.content)
        var values: [String: [String]] = [:]
        func add(_ value: String, to id: String) {
            guard !value.isEmpty, values[id]?.contains(value) != true else { return }
            values[id, default: []].append(value)
        }
        if let header = CharacterRuleRowValues.header(of: content)?.header { add(header.type, to: typeId) }
        let requirements = CharacterRuleListFill.requirements(of: row, classes: classes)
        for requirement in requirements {
            add(requirement.value, to: classId)
            // Without a class, a level of 1 that no row wrote is none.
            if !requirement.value.isEmpty || row.level != nil { add(String(requirement.level), to: levelId) }
            if requirement.rank > 1 { add(String(requirement.rank), to: rankId) }
        }
        for value in CharacterRuleRowValues.values(in: content) {
            values[value.name.lowercased(), default: []].append(value.value)
        }
        return values.mapValues { $0.joined(separator: ", ") }
    }

    /// The entries of the rows that `existing` has no step of yet, with their checked fields.
    static func entries(
        rows: [CharacterRuleRun.Row], classes: [CharacterRuleListFill.ClassName], fields: [Field],
        existing: [CharacterCreationRule.Step]
    ) -> [CharacterRuleTableImport.Entry] {
        var seen = Set(existing.map { $0.title.withoutLink().lowercased() })
        let checked = fields.filter { $0.isOn && !cleanName($0.name).isEmpty }
        return rows.compactMap { row in
            let name = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            let found = values(of: row, classes: classes)
            var order: [String] = []
            var joined: [String: [String]] = [:]
            for field in checked {
                let value: String
                if field.isOwn {
                    value = field.fixedValue.isEmpty ? lookUp(cleanName(field.name), in: plain(row.content)) : field.fixedValue
                } else if let read = found[field.id] {
                    value = read
                } else {
                    continue
                }
                let key = cleanName(field.name)
                if joined[key] == nil { order.append(key) }
                // Two fields of one name become one value step.
                joined[key, default: []] += value.isEmpty ? [] : [value]
            }
            return CharacterRuleTableImport.Entry(
                name: name, tableLink: row.link,
                values: order.map { .init(name: $0, value: joined[$0, default: []].joined(separator: ", ")) },
                requirements: requirements(of: row, classes: classes, fields: checked)
            )
        }
    }

    /// Who may take the entry in the list: the classes of the row while the class is checked, else its level alone while
    /// that is. A class of the user's own counts for rows without one.
    private static func requirements(
        of row: CharacterRuleRun.Row, classes: [CharacterRuleListFill.ClassName], fields checked: [Field]
    ) -> [RuleStepRequirement] {
        var all = CharacterRuleListFill.requirements(of: row, classes: classes)
        // The value that holds the class is named as its value step is.
        if let field = checked.first(where: { $0.id == classId }) {
            for index in all.indices where !all[index].value.isEmpty {
                all[index].name = cleanName(field.name)
            }
        }
        let className = String(localized: "Class", bundle: .module)
        if !all.contains(where: { !$0.value.isEmpty }),
           let own = checked.first(where: { $0.isOwn && cleanName($0.name).localizedCaseInsensitiveCompare(className) == .orderedSame }),
           !own.fixedValue.isEmpty {
            return [RuleStepRequirement(name: cleanName(own.name), value: own.fixedValue, level: row.level ?? 1, rank: row.maximumRank ?? 1)]
        }
        if checked.contains(where: { $0.id == classId }) { return all }
        guard checked.contains(where: { $0.id == levelId }), let first = all.first else { return [] }
        return [RuleStepRequirement(name: "", value: "", level: first.level, rank: first.rank)]
    }

    static func cleanName(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: ":= ").union(.newlines))
    }

    /// The text of a row as it is read and shown: links by their names, without bold marks.
    static func plain(_ content: String) -> String {
        content.withoutLink().replacing("**", with: "")
    }

    /// What follows `name` in the text, up to the next comma or line end; empty when the text does not have it.
    static func lookUp(_ name: String, in content: String) -> String {
        var cursor = content.startIndex
        while let range = content.range(of: name, options: .caseInsensitive, range: cursor..<content.endIndex) {
            cursor = range.upperBound
            let startsWord = range.lowerBound == content.startIndex || !content[content.index(before: range.lowerBound)].isLetter
            guard startsWord, content[range.upperBound...].first?.isLetter != true else { continue }
            let rest = content[range.upperBound...].drop { $0 == ":" || $0 == "=" || $0 == " " }
            let value = rest.prefix { $0 != "," && $0 != ";" && !$0.isNewline }
            return value.trimmingCharacters(in: .whitespaces)
        }
        return ""
    }

    /// Where the fields of `content` (as `plain` gives it) stand, each with its field id.
    static func marks(in content: String) -> [(field: String, range: Range<String.Index>)] {
        var marks: [(field: String, range: Range<String.Index>)] = []
        guard let line = content.split(whereSeparator: \.isNewline).first else { return [] }
        let header = CharacterRuleRowValues.header(of: content)?.header
        var cursor = line.startIndex
        func mark(_ text: String, as field: String) {
            guard !text.isEmpty, let range = content.range(of: text, range: cursor..<line.endIndex) else { return }
            marks.append((field, range))
            cursor = range.upperBound
        }
        if let header { mark(header.type, as: typeId) }
        let requirements = header?.classes ?? RuleTableText.requirements(in: String(line))
        for requirement in requirements {
            mark(requirement.name, as: classId)
            mark(String(requirement.level), as: levelId)
        }
        // "Stufe 3" alone.
        if requirements.isEmpty, let match = line.wholeMatch(of: #/\s*(?i:stufe|level|grad|rang|ระดับ)\s*(\d{1,2})\s*/#) {
            marks.append((levelId, match.1.startIndex..<match.1.endIndex))
        }
        return marks + CharacterRuleRowValues.ranges(in: content).map { (field: $0.column, range: $0.range) }
    }
}

#endif
