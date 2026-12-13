// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

/// What the review of "New Adventure from PDF" does to the items an import made: reads their name and description, changes
/// them, deletes them (and takes their link out of the Adventure). It holds no state of its own; the review model keeps it.
@MainActor
struct AdventurePdfReviewController {
    let root: AdventureRootModel

    /// The name and the description of an item as they are saved now; `nil` when it is gone. The text of an entry of the
    /// Adventure is its description.
    func fields(of item: AdventureReviewItem, adventureId: UUID) -> (name: String, description: String)? {
        switch item.kind {
        case .entry:
            guard let entry = entry(of: item, adventureId: adventureId) else { return nil }
            return (entry.name, entry.content)
        default:
            guard let itemId = item.itemId, let model = itemRoot(of: item.kind)?.itemControllable.itemSync(for: itemId) else { return nil }
            return (model.name, model.description)
        }
    }

    /// Whether the item still exists.
    func exists(_ item: AdventureReviewItem, adventureId: UUID) -> Bool {
        fields(of: item, adventureId: adventureId) != nil
    }

    // MARK: - Change

    /// Saves a new name and description. A Photo, Map, Character or Table keeps its link in the Adventure, with the new name
    /// as its label.
    /// - Returns: the item with its new name and link.
    func change(_ item: AdventureReviewItem, name: String, description: String, adventureId: UUID) -> AdventureReviewItem {
        var changed = item
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch item.kind {
        case .entry:
            guard let entryId = item.entryId else { return item }
            root.editController.update(itemId: adventureId, entryId: entryId, name: name, content: description, forceSave: true)
            changed.name = name
        default:
            guard let itemId = item.itemId, let itemRoot = itemRoot(of: item.kind) else { return item }
            itemRoot.editControllable.reset(name: name, description: description, tags: nil, itemId: itemId, forceSave: true)
            changed.name = name
            if let link = item.link, let module = Self.module(of: item.kind), !name.isEmpty {
                let renamed = LinkBuilder.markdown(name: name, module: module, itemId: itemId)
                if renamed != link {
                    replaceLink(link, with: renamed, adventureId: adventureId)
                    changed.link = renamed
                }
            }
        }
        return changed
    }

    // MARK: - Delete

    /// Deletes the item. A Photo, Map, Character or Table is deleted with the Photo that belongs to it, its link is taken out
    /// of the Adventure, and the text of the PDF that went into it comes back as text of the Adventure (`restoresText`).
    func delete(_ item: AdventureReviewItem, adventureId: UUID, restoresText: Bool = true) async {
        switch item.kind {
        case .entry:
            guard let entryId = item.entryId else { return }
            changeEntries(of: adventureId) { entries in entries.removeAll { $0.id == entryId } }
        default:
            if let itemId = item.itemId, let itemRoot = itemRoot(of: item.kind) {
                await itemRoot.editControllable.delete(itemId: itemId)
            }
            if let photoId = item.photoId {
                await root.photoRoot.editControllable.delete(itemId: photoId)
            }
            let restores = restoresText && item.kind != .photo
            takeOut(item, adventureId: adventureId, restoring: restores ? item.sourceText : "")
        }
    }

    // MARK: - Change the type

    /// What an item can be made into.
    enum Retype: Sendable, Equatable {
        case photo, map, character, table
        /// Text of the Adventure.
        case text

        var title: String {
            switch self {
            case .photo: String(localized: "Photo", bundle: .module)
            case .map: String(localized: "Map", bundle: .module)
            case .character: String(localized: "Character", bundle: .module)
            case .table: String(localized: "Table", bundle: .module)
            case .text: String(localized: "Adventure Text", bundle: .module)
            }
        }
    }

    /// What a change of type did.
    enum RetypeOutcome: Equatable {
        /// The item is gone; its text is text of the Adventure again.
        case removed
        /// The item became these items.
        case replaced([AdventureReviewItem])
        /// Nothing changed; the reason, for the user.
        case failed(String)
    }

    /// The types an item of `kind` can be made into.
    static func retypes(of kind: AdventureReviewItem.Kind) -> [Retype] {
        switch kind {
        case .photo: [.map]
        case .map: [.photo, .text]
        case .character, .table: [.text]
        case .entry: [.table, .character]
        }
    }

    /// Makes `item` an item of another type. A Photo becomes a Map (its background, no rooms), a Map becomes a Photo (its rooms
    /// become text of the Adventure), a Map, Table or Character text of the Adventure; the text of an entry is read as a Table of the pages it is on (described in `language`,
    /// the language of the PDF when it is `nil`), or as the stat block of a Character, and the entry keeps the link instead of
    /// the text.
    func retype(
        _ item: AdventureReviewItem, to target: Retype, adventureId: UUID, pdfId: UUID, language: OutputLanguage? = nil,
        templateId: UUID? = nil
    ) async -> RetypeOutcome {
        switch (item.kind, target) {
        case (.photo, .map):
            guard let photoId = item.itemId else { return .failed(Self.missing) }
            // The Photo stays as the background of the Map.
            let mapId = await root.mapRoot.addMap(named: item.name, photoId: photoId)
            var map = AdventureReviewItem(kind: .map, itemId: mapId, name: item.name, page: item.page, areas: item.areas, photoId: photoId)
            if let old = item.link {
                map.link = LinkBuilder.markdown(name: item.name, module: .map, itemId: mapId)
                replaceLink(old, with: map.link ?? old, adventureId: adventureId)
            }
            return .replaced([map])
        case (.map, .photo):
            guard let mapId = item.itemId, let photoId = item.photoId else { return .failed(Self.missing) }
            // The Photo is the Map's background and stays; the Map and its rooms go.
            await root.mapRoot.editControllable.delete(itemId: mapId)
            var photo = AdventureReviewItem(kind: .photo, itemId: photoId, name: item.name, page: item.page, areas: item.areas)
            if let old = item.link {
                photo.link = LinkBuilder.markdown(name: item.name, module: .photo, itemId: photoId)
                replaceLink(old, with: photo.link ?? old, adventureId: adventureId)
            }
            if !item.sourceText.isEmpty {
                changeEntries(of: adventureId) { $0.append(AdventureEntryModel(id: UUID(), name: item.name, content: item.sourceText)) }
            }
            return .replaced([photo])
        case (.map, .text), (.table, .text), (.character, .text):
            await delete(item, adventureId: adventureId, restoresText: true)
            return .removed
        case (.entry, .table):
            return await entryAsTable(item, adventureId: adventureId, pdfId: pdfId, language: language)
        case (.entry, .character):
            return await entryAsCharacter(item, adventureId: adventureId, templateId: templateId)
        default:
            return .failed(Self.missing)
        }
    }

    private static var missing: String {
        String(localized: "This item cannot be changed.", bundle: .module)
    }

    private func entryAsTable(
        _ item: AdventureReviewItem, adventureId: UUID, pdfId: UUID, language: OutputLanguage?
    ) async -> RetypeOutcome {
        guard let entry = entry(of: item, adventureId: adventureId), let entryId = item.entryId else { return .failed(Self.missing) }
        let pages = Set(item.areas.map(\.page) + [item.page])
        let content: PdfTableContent
        do {
            content = try await root.pdfRoot.tableContent(for: pdfId, pageNumbers: pages, language: language)
        } catch {
            return .failed(error.localizedDescription)
        }
        guard !content.isEmpty else {
            return .failed(String(localized: "No table was found on page \(item.page).", bundle: .module))
        }
        let imported = await root.tableRoot.importPdfTables(content)
        guard !imported.isEmpty else { return .failed(Self.missing) }
        let items = imported.map { table in
            AdventureReviewItem(
                kind: .table, itemId: table.id, name: table.name, page: table.page, areas: item.areas,
                link: LinkBuilder.markdown(name: table.name, module: .table, itemId: table.id), sourceText: entry.content
            )
        }
        // The text of the entry is the table now: only the first table carries it back, should the user delete it.
        var linked = items
        for index in linked.indices.dropFirst() { linked[index].sourceText = "" }
        setContent(of: entryId, to: linked.compactMap(\.link).joined(separator: " · "), adventureId: adventureId)
        return .replaced(linked)
    }

    private func entryAsCharacter(_ item: AdventureReviewItem, adventureId: UUID, templateId: UUID?) async -> RetypeOutcome {
        guard let entry = entry(of: item, adventureId: adventureId), let entryId = item.entryId else { return .failed(Self.missing) }
        guard let creature = AdventureStatBlockReader.character(from: entry.content, name: entry.name, page: item.page) else {
            return .failed(String(localized: "The text of this entry is no stat block.", bundle: .module))
        }
        let saved = await root.characterRoot.importPdfCreatures(PdfCreatureContent(name: entry.name, creatures: [creature]), templateId: templateId)
        guard let imported = saved[creature.segmentIndex] else { return .failed(Self.missing) }
        let link = LinkBuilder.markdown(name: imported.name, module: .value, itemId: imported.id)
        setContent(of: entryId, to: link, adventureId: adventureId)
        return .replaced([AdventureReviewItem(
            kind: .character, itemId: imported.id, name: imported.name, page: item.page, areas: item.areas, link: link,
            sourceText: entry.content, photoId: imported.photoId
        )])
    }

    private func setContent(of entryId: UUID, to content: String, adventureId: UUID) {
        changeEntries(of: adventureId) { entries in
            if let index = entries.firstIndex(where: { $0.id == entryId }) { entries[index].content = content }
        }
    }

    // MARK: - Entries of the Adventure

    /// Takes `item`'s link out of the entries. Where that leaves an entry empty it is removed, or holds `text` instead; where
    /// the entry has more, `text` is added after it. Without a link in any entry `text` is a new entry.
    func takeOut(_ item: AdventureReviewItem, adventureId: UUID, restoring text: String) {
        changeEntries(of: adventureId) { entries in
            var restored = text.isEmpty
            if let link = item.link {
                for index in entries.indices.reversed() where entries[index].content.contains(link) {
                    let rest = Self.removing(link, from: entries[index].content)
                    if rest.isEmpty {
                        if restored {
                            entries.remove(at: index)
                        } else {
                            entries[index].content = text
                            restored = true
                        }
                    } else if !restored {
                        entries[index].content = rest + "\n\n" + text
                        restored = true
                    } else {
                        entries[index].content = rest
                    }
                }
            }
            if !restored {
                entries.append(AdventureEntryModel(id: UUID(), name: item.name, content: text))
            }
        }
    }

    func replaceLink(_ link: String, with replacement: String, adventureId: UUID) {
        changeEntries(of: adventureId) { entries in
            for index in entries.indices where entries[index].content.contains(link) {
                entries[index].content = entries[index].content.replacingOccurrences(of: link, with: replacement)
            }
        }
    }

    /// `content` without `link` and the separator next to it (the links of an entry stand in one line, divided by " · ").
    static func removing(_ link: String, from content: String) -> String {
        var text = content
        for pattern in [" · " + link, link + " · ", link] {
            if let range = text.range(of: pattern) {
                text.removeSubrange(range)
                break
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The entries of the Adventure, changed by `change` and saved.
    private func changeEntries(of adventureId: UUID, _ change: (inout [AdventureEntryModel]) -> Void) {
        guard let original = root.itemController.itemSync(for: adventureId, noGame: true) else { return }
        var entries = original.entries
        change(&entries)
        guard entries != original.entries else { return }
        let copy = original.copy()
        copy.entries = entries
        root.itemController.replace(model: copy, isInsert: false, forceSave: true)
    }

    private func entry(of item: AdventureReviewItem, adventureId: UUID) -> AdventureEntryModel? {
        guard let entryId = item.entryId else { return nil }
        return root.itemController.itemSync(for: adventureId, noGame: true)?.entries.first { $0.id == entryId }
    }

    // MARK: - Modules

    func itemRoot(of kind: AdventureReviewItem.Kind) -> (any ItemRootControllable)? {
        switch kind {
        case .photo: root.photoRoot
        case .map: root.mapRoot
        case .character: root.characterRoot
        case .table: root.tableRoot
        case .entry: nil
        }
    }

    static func module(of kind: AdventureReviewItem.Kind) -> NetworkModules? {
        switch kind {
        case .photo: .photo
        case .map: .map
        case .character: .value
        case .table: .table
        case .entry: nil
        }
    }
}

#endif
