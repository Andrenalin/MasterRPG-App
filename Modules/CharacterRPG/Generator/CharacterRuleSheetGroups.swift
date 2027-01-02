// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG

extension CharacterTemplate {
    /// The title of the group each of `names` has in this sheet, by the name in folded form. A short form ("KÖR") is the
    /// one value of the sheet that starts with it.
    func groupTitles(of names: [String]) -> [String: String] {
        var titles: [String: String] = [:]
        var known: [String] = []
        for section in sections where !section.title.isEmpty {
            for entry in section.entries where titles[entry.name.foldedKey] == nil {
                titles[entry.name.foldedKey] = section.title
                known.append(entry.name)
            }
        }
        let shortForms = names.filter { titles[$0.foldedKey] == nil && $0.count <= 4 && $0 == $0.uppercased() }
        for (short, full) in CharacterRuleSheet.fullNames(of: shortForms, among: known) {
            titles[short.foldedKey] = titles[full.foldedKey]
        }
        return titles
    }
}

extension CharacterRuleSheet {
    /// This sheet with each field in the group the character sheet `layout` has a value of its name in. Fields that have a
    /// group, and the values of single chosen entries, stay where they are.
    func grouped(like layout: CharacterTemplate) -> CharacterRuleSheet {
        let titles = layout.groupTitles(of: fields.map(\.name))
        var sheet = self
        var known = Set(groups.map(\.foldedKey))
        for index in sheet.fields.indices {
            let field = sheet.fields[index]
            guard field.group == nil, !field.isPerEntry, let title = titles[field.name.foldedKey] else { continue }
            sheet.fields[index].group = title
            if known.insert(title.foldedKey).inserted { sheet.groups.append(title) }
        }
        return sheet
    }
}

extension CharacterImportResult {
    /// The same entries, each in the group the character sheet `layout` has a value of its name in; the others stay.
    func grouped(like layout: CharacterTemplate) -> CharacterImportResult {
        let titles = layout.groupTitles(of: sections.flatMap(\.entries).map { $0.name.withoutLink() })
        var order: [String] = []
        var grouped: [String: (id: UUID, title: String, entries: [Entry])] = [:]
        // The groups there are keep their place, before those the sheet adds.
        for section in sections where grouped[section.title.foldedKey] == nil {
            order.append(section.title.foldedKey)
            grouped[section.title.foldedKey] = (section.id, section.title, [])
        }
        for section in sections {
            for entry in section.entries {
                let title = titles[entry.name.withoutLink().foldedKey] ?? section.title
                if grouped[title.foldedKey] == nil {
                    order.append(title.foldedKey)
                    grouped[title.foldedKey] = (UUID(), title, [])
                }
                grouped[title.foldedKey]?.entries.append(entry)
            }
        }
        return CharacterImportResult(
            sections: order.compactMap { grouped[$0] }.filter { !$0.entries.isEmpty }
                .map { Section(id: $0.id, title: $0.title, entries: $0.entries) },
            pendingDice: pendingDice
        )
    }
}

public extension CharacterRootModel {
    /// The groups of the character sheet `pdfId` and the names of their values, as "New Character from PDF" reads them:
    /// what Characters and monsters are grouped like where no template Character is chosen.
    @MainActor
    func characterSheetLayout(pdfId: UUID) async throws -> CharacterTemplate {
        let content = try await pdfRoot.sourceContent(for: pdfId)
        let result = await CharacterSheetImport.result(from: content.pairs)
        return CharacterTemplate(sections: result.sections.map { section in
            CharacterTemplate.Section(
                title: section.title,
                entries: section.entries.map { CharacterTemplate.Entry(name: $0.name, kind: $0.kind, supportsDice: false) }
            )
        })
    }
}

#endif
