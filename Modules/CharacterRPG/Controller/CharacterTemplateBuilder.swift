// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// A reference Character as the structure a sheet is read into.
struct CharacterTemplateBuild: Sendable, Equatable {
    let template: CharacterTemplate
    /// The reference had more entries than the import reads; the rest is not in the template.
    let wasCut: Bool
}

/// Turns the reference Character into a `CharacterTemplate`: its entries (name, type, a short
/// example, whether it carries dice), with the groups of the reference as sections. Like
/// `CharacterSheetText`, a group is followed into its sub-Character, to a depth and without
/// visiting one twice.
enum CharacterTemplateBuilder {
    /// Entries of the reference the import reads. A request answers about a dozen entries, so a
    /// larger reference would take very long.
    static let maximumEntries = 150

    /// - Parameter resolve: looks up the sub-Character of a group entry.
    @MainActor static func build(from reference: ValueModel, resolve: @escaping (UUID) -> ValueModel?) -> CharacterTemplateBuild {
        var state = State(resolve: resolve, visited: [reference.id])
        state.add(model: reference, sectionId: UUID(), title: "", depth: 0)
        return CharacterTemplateBuild(
            template: CharacterTemplate(sections: state.sections),
            wasCut: state.wasCut
        )
    }

    private struct State {
        let resolve: (UUID) -> ValueModel?
        var visited: Set<UUID>
        var sections: [CharacterTemplate.Section] = []
        var entryCount = 0
        var wasCut = false

        @MainActor mutating func add(model: ValueModel, sectionId: UUID, title: String, depth: Int) {
            var entries: [CharacterTemplate.Entry] = []
            var tableIds: [UUID] = []
            var children: [(title: String, group: ValueModel)] = []
            for entry in model.entries where !entry.isGroupHidden {
                if let groupId = entry.valueId {
                    guard depth < CharacterSheetText.maximumGroupDepth,
                          visited.insert(groupId).inserted,
                          let group = resolve(groupId) else { continue }
                    let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    children.append((name.isEmpty ? group.name : name, group))
                    continue
                }
                let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                guard entryCount < CharacterTemplateBuilder.maximumEntries else {
                    wasCut = true
                    continue
                }
                entryCount += 1
                for link in LinkReplaceController.links(for: entry.name + " " + entry.value) where link.module == .table && !tableIds.contains(link.itemId) {
                    tableIds.append(link.itemId)
                }
                entries.append(CharacterTemplate.Entry(
                    name: name,
                    kind: Self.kind(of: entry.type),
                    supportsDice: entry.supportsDice && entry.diceId != nil,
                    example: CharacterTemplate.example(from: entry.value),
                    formula: formula(of: entry)
                ))
            }
            sections.append(CharacterTemplate.Section(id: sectionId, title: title, entries: entries, tableIds: tableIds))
            for child in children {
                let childId = UUID()
                add(model: child.group, sectionId: childId, title: child.title, depth: depth + 1)
            }
        }

        /// The value link of a number: its value with `{0}`, `{1}` … for the links to other entries,
        /// and those entries' names. `nil` for a plain number and for a link that does not lead to an
        /// entry the reference has.
        @MainActor func formula(of entry: ValueEntryModel) -> CharacterTemplate.Formula? {
            guard entry.canCalculate else { return nil }
            let links = LinkReplaceController.links(for: entry.value)
            guard !links.isEmpty else { return nil }
            var text = entry.value
            var names: [String] = []
            for link in links {
                guard link.module == .value, let entryId = link.entryId,
                      let target = resolve(link.itemId),
                      let referenced = target.entries.first(where: { $0.id == entryId }),
                      let range = text.range(of: link.originalMarkDown) else { return nil }
                text.replaceSubrange(range, with: "{\(names.count)}")
                names.append(referenced.name.withoutLink())
            }
            return CharacterTemplate.Formula(text: text, referenceNames: names)
        }

        static func kind(of type: ValueEntryModel.ValueType) -> CharacterTemplate.ValueKind {
            switch type {
            case .text: .text
            case .number: .number
            case .decimal: .decimal
            case .selection: .selection
            }
        }
    }
}

#endif
