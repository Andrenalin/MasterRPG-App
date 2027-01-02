// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Observation

/// The review of "New Rules from Table…": the fields found in the rows of one Table, which of them the Rules get, and those
/// the user adds.
@MainActor @Observable
final class CharacterRuleTableImportModel {
    /// A row of the Table as it is written, to show where the fields were found.
    struct Example: Equatable, Identifiable {
        var id: Int
        var name: String
        var content: String
    }

    init(tables: [CharacterRuleTableChoice], steps: CharacterRuleListSteps) {
        self.tables = tables
        self.steps = steps
    }

    private let tables: [CharacterRuleTableChoice]
    private let steps: CharacterRuleListSteps
    private var rows: [CharacterRuleRun.Row] = []
    /// What the Rules choose, by which a short class name gets its value and full name.
    @ObservationIgnored var classOptions: [CharacterRuleListFill.ClassOption] = []

    var tableId: UUID? {
        didSet {
            guard tableId != oldValue else { return }
            load()
        }
    }

    private(set) var tableName = ""
    var classes: [CharacterRuleListFill.ClassName] = []
    var fields: [CharacterRuleTableScan.Field] = []
    /// How many rows are new to the list of the Table's name.
    private(set) var entryCount = 0
    /// Whether that list has rows of the Table already; they are left as they are.
    private(set) var hasKnownRows = false
    private(set) var examples: [Example] = []

    private func load() {
        let choice = tables.first { $0.id == tableId }
        let table = choice.flatMap(steps.table)
        rows = table.map(CharacterRuleRun.rows) ?? []
        tableName = table?.name ?? ""
        let valueName = String(localized: "Class", bundle: .module)
        // "KRI" is written as the class the Rules choose ("Krieger"): a Character holds that.
        classes = CharacterRuleListFill.classNames(in: rows).map { short in
            let found = CharacterRuleListFill.option(for: short, among: classOptions)
            return CharacterRuleListFill.ClassName(
                short: short, valueName: found?.name ?? valueName, value: found?.value ?? short
            )
        }
        // A field the user added stays when another Table is chosen.
        fields = CharacterRuleTableScan.fields(of: rows, classes: classes) + fields.filter(\.isOwn)
        examples = Self.examples(of: rows, classes: classes)
        let new = entries(existing: existingList().steps).count
        entryCount = new
        hasKnownRows = new < entries(existing: []).count
    }

    /// The rows that show the most: those with the most fields, in the order of the Table.
    private static func examples(of rows: [CharacterRuleRun.Row], classes: [CharacterRuleListFill.ClassName]) -> [Example] {
        let scores = rows.map { CharacterRuleTableScan.values(of: $0, classes: classes).count }
        return rows.indices.filter { scores[$0] > 0 }
            .sorted { scores[$0] == scores[$1] ? $0 < $1 : scores[$0] > scores[$1] }
            .prefix(exampleCount)
            .sorted()
            .map { Example(id: $0, name: rows[$0].value, content: CharacterRuleTableScan.plain(rows[$0].content)) }
    }

    private static let exampleCount = 3

    /// Adds a field the scan did not find. One of a name that is there is checked instead.
    func addField(name: String, value: String) {
        let name = CharacterRuleTableScan.cleanName(name)
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let index = fields.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            fields[index].isOn = true
            if !value.isEmpty {
                fields[index].isOwn = true
                fields[index].fixedValue = value
            }
            return
        }
        fields.append(CharacterRuleTableScan.Field(
            id: "own:\(name.lowercased())", name: name, isOn: true, isOwn: true, fixedValue: value
        ))
    }

    private func existingList() -> (id: UUID?, steps: [CharacterCreationRule.Step]) {
        let id = steps.lists().first { $0.name.localizedCaseInsensitiveCompare(tableName) == .orderedSame }?.id
        return (id, id.flatMap { steps.rule($0)?.steps } ?? [])
    }

    private func entries(existing: [CharacterCreationRule.Step]) -> [CharacterRuleTableImport.Entry] {
        CharacterRuleTableScan.entries(rows: rows, classes: classes, fields: fields, existing: existing)
    }

    /// Saves the Rules of the rows that are new.
    func fill() {
        let list = existingList()
        let entries = entries(existing: list.steps)
        guard !entries.isEmpty else { return }
        steps.importTable(CharacterRuleTableImport(name: tableName, listId: list.id, entries: entries))
    }
}

#endif
