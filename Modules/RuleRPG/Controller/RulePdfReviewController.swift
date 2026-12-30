// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import TableRPG

/// What the review of "New Rule from PDF" does to the items an import made. It holds no state of its own; the review model
/// keeps it.
@MainActor
struct RulePdfReviewController {
    let ruleRoot: RuleRootModel
    let tableRoot: any ItemRootControllable
    let characterRoot: any ItemRootControllable
    let photoRoot: any ItemRootControllable
    /// What the import took from the library: nothing here deletes it, and only what was added to it is changed.
    var reuse = ImportReuse()

    func root(of kind: RuleReviewItem.Kind) -> any ItemRootControllable {
        switch kind {
        case .rule: ruleRoot
        case .character: characterRoot
        case .table: tableRoot
        }
    }

    /// The name of the item as it is saved now; `nil` when it is gone. An item the user deleted in its editor is in the
    /// Trash, where it is still found: for the review it is gone.
    func name(of item: RuleReviewItem) -> String? {
        guard let model = root(of: item.kind).itemControllable.itemSync(for: item.itemId, noGame: true), !model.isHidden else { return nil }
        return model.name
    }

    /// Takes the links to the Tables `removed` out of the Rules of `items`.
    func removeLinks(to removed: [RuleReviewItem], from items: [RuleReviewItem]) {
        let links = removed.compactMap(\.link).map { ($0, String?.none) }
        change(links: links, in: items)
    }

    /// Follows the Tables that were renamed or deleted in the review: the links of the Rules get the new name, or leave.
    /// - Returns: the items with the links as they are written now.
    func cleanLinks(items: [RuleReviewItem]) -> [RuleReviewItem] {
        var items = items
        var links: [(String, String?)] = []
        for index in items.indices {
            guard let old = items[index].link else { continue }
            guard let name = name(of: items[index]) else {
                links.append((old, nil))
                items[index].link = nil
                continue
            }
            guard !name.isEmpty else { continue }
            let new = LinkBuilder.markdown(name: name, module: .table, itemId: items[index].itemId)
            guard new != old else { continue }
            links.append((old, new))
            items[index].link = new
        }
        change(links: links, in: items)
        return items
    }

    private func change(links: [(old: String, new: String?)], in items: [RuleReviewItem]) {
        guard !links.isEmpty else { return }
        for item in items where item.kind == .rule {
            let origin = reuse.origin(of: item.itemId)
            guard origin != .reused, let rule = ruleRoot.itemController.itemSync(for: item.itemId, noGame: true) else { continue }
            let added = Set(origin.additions.compactMap(\.entryId))
            var steps: [UUID: RuleStep?] = [:]
            for entry in rule.entries where origin.isMade || added.contains(entry.id) {
                let content = links.reduce(entry.content) { RulePdfLinks.replacing($1.old, with: $1.new, in: $0) }
                if content != entry.content {
                    ruleRoot.editController.update(itemId: item.itemId, entryId: entry.id, name: entry.name, content: content, forceSave: true)
                }
                if let step = entry.step {
                    let changed = links.reduce(RuleStep?.some(step)) { current, link in
                        current.flatMap { RulePdfLinks.replacing(link.old, with: link.new, in: $0) }
                    }
                    if changed != step { steps[entry.id] = changed }
                }
            }
            if !steps.isEmpty, let updated = ruleRoot.editController.editModel(for: item.itemId) {
                for (entryId, step) in steps {
                    updated[entryId].step = step
                }
                ruleRoot.editController.save(
                    updated: updated, message: String(localized: "Change Rule Steps", bundle: .ruleModule), forceSave: true
                )
            }
            ruleRoot.linkControllable.validateLinks(on: item.itemId)
        }
    }

    /// Deletes the items (a Character with its portrait), then the folders the import made for them once they are empty.
    /// - Parameter pdfName: the folders the import makes are named like the PDF, and only such a folder is deleted. A folder
    ///   the user made or moved items into stays.
    func delete(_ items: [RuleReviewItem], pdfName: String) async {
        let folderName = pdfName.trimmingCharacters(in: .whitespacesAndNewlines)
        var folders: [(root: any ItemRootControllable, id: UUID)] = []
        func delete(_ itemId: UUID, in itemRoot: any ItemRootControllable) async {
            // One the library had before stays, and loses only what the import added to it.
            guard !reuse.keeps(itemId) else {
                await itemRoot.itemControllable.removeImportAdditions(reuse.origin(of: itemId).additions)
                return
            }
            if let parentId = itemRoot.itemControllable.itemSync(for: itemId)?.parentId,
               !folders.contains(where: { $0.id == parentId }) {
                folders.append((itemRoot, parentId))
            }
            await itemRoot.editControllable.delete(itemId: itemId)
        }
        for item in items {
            // The groups of a Character (a monster has those of its blueprint) stay when it is deleted: they go after it.
            let groupIds = item.kind == .character && !reuse.keeps(item.itemId)
                ? (characterRoot as? CharacterRootModel)?.groupIds(of: item.itemId) ?? []
                : []
            await delete(item.itemId, in: root(of: item.kind))
            for groupId in groupIds {
                await delete(groupId, in: characterRoot)
            }
            if let photoId = item.photoId {
                await delete(photoId, in: photoRoot)
            }
        }
        // The Dice made for the deleted Tables are no review items of their own.
        let diceIds = Set(items.compactMap { reuse.keeps($0.itemId) ? nil : $0.diceId })
        await (tableRoot as? TableRootModel)?.deleteUnusedDice(diceIds)
        for folder in folders {
            let controllable = folder.root.itemControllable
            guard let folderItem = controllable.itemSync(for: folder.id),
                  folderItem.name.trimmingCharacters(in: .whitespacesAndNewlines) == folderName,
                  !controllable.itemDataModel.items.contains(where: { controllable.itemSync(for: $0)?.parentId == folder.id }) else { continue }
            await folder.root.editControllable.delete(itemId: folder.id)
        }
    }
}

#endif
