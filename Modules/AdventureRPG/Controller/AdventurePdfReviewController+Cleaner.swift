// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// The cleaner that runs when the review is done: the links of the Adventure follow what the review left of the items.
extension AdventurePdfReviewController {
    /// What the cleaner did to the links of the Adventure.
    struct CleanReport: Equatable {
        /// Links to items that are gone, taken out of the entries.
        var removed = 0
        /// Links whose label is the new name of the item they point to.
        var renamed = 0
    }

    /// Cleans the links of the Adventure, then lets the modules repair the links of what is left:
    /// - a link to a Photo, Map, Character or Table (or an entry of it) that does not exist any more is taken out of its entry
    ///   (a link in the middle of a text becomes its name); an entry that was only that link goes with it,
    /// - a link whose label differs from the name its item has now (the user renamed it in the review) gets the new name,
    /// - `validateLinks`, what "Validate & Repair" does, runs on the Adventure and on every item the review kept, which repairs
    ///   the links of the other modules and rebuilds the link register.
    @discardableResult
    func cleanLinks(adventureId: UUID, items: [AdventureReviewItem]) -> CleanReport {
        var report = CleanReport()
        // In an Adventure the library had, only what the import added or pointed anew is cleaned.
        let changeable = changeableEntryIds(of: adventureId)
        changeEntries(of: adventureId) { entries in
            for index in entries.indices.reversed() where changeable?.contains(entries[index].id) ?? true {
                let before = entries[index].content
                var content = before
                var handled = Set<String>()
                for link in LinkReplaceController.links(for: before) {
                    // Identical links are dealt with together.
                    guard handled.insert(link.originalMarkDown).inserted else { continue }
                    guard link.command == nil, let kind = Self.kind(of: link.module), let itemRoot = itemRoot(of: kind) else { continue }
                    // An item the user deleted in its editor is in the Trash, where it is still found: for the Adventure it is gone.
                    guard let target = itemRoot.itemControllable.itemSync(for: link.itemId, noGame: true), !target.isHidden else {
                        content = Self.withoutLink(link.originalMarkDown, named: link.name, in: content)
                        report.removed += 1
                        continue
                    }
                    let currentName: String
                    if let entryId = link.entryId {
                        guard let entry = target.entries.first(where: { $0.id == entryId }) else {
                            content = Self.withoutLink(link.originalMarkDown, named: link.name, in: content)
                            report.removed += 1
                            continue
                        }
                        currentName = entry.name
                    } else {
                        currentName = target.name
                    }
                    guard !currentName.isEmpty, currentName != link.name else { continue }
                    let renamed = LinkBuilder.markdown(
                        name: currentName, module: link.module, linkNumber: link.linkNumber, itemId: link.itemId, entryId: link.entryId
                    )
                    if renamed != link.originalMarkDown {
                        content = content.replacingOccurrences(of: link.originalMarkDown, with: renamed)
                        report.renamed += 1
                    }
                }
                guard content != before else { continue }
                if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    entries.remove(at: index)
                } else {
                    entries[index].content = content
                }
            }
        }
        if changeable?.isEmpty != true { root.linkControllable.validateLinks(on: adventureId) }
        for item in items where item.kind != .entry {
            guard let itemId = item.itemId, let itemRoot = itemRoot(of: item.kind) else { continue }
            itemRoot.linkControllable.validateLinks(on: itemId)
        }
        return report
    }

    /// `content` without the link `markdown` to an item that is gone: a link that stands alone (on its own line, or between
    /// the " · " of a line of links) is taken out; one in the middle of a text is replaced by its label.
    /// Every occurrence of `markdown` in `content` is dealt with in one go.
    static func withoutLink(_ markdown: String, named name: String, in content: String) -> String {
        var lines: [String] = []
        for line in content.components(separatedBy: "\n") {
            guard line.contains(markdown) else {
                lines.append(line)
                continue
            }
            let parts = line.components(separatedBy: " · ")
            let kept = parts.filter { $0.trimmingCharacters(in: .whitespaces) != markdown }
            if kept.isEmpty { continue }
            // What stands next to the dead link stays; one in the middle of a text becomes its label.
            lines.append(kept.joined(separator: " · ").replacingOccurrences(of: markdown, with: name))
        }
        var text = lines.joined(separator: "\n")
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The kind of review item the links of `module` point to.
    static func kind(of module: NetworkModules) -> AdventureReviewItem.Kind? {
        switch module {
        case .photo: .photo
        case .map: .map
        case .value: .character
        case .table: .table
        default: nil
        }
    }
}

#endif
