// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

/// What the review of "New Adventure from PDF" does to the items an import made: reads their name and description, changes
/// their type, deletes them (and takes their link out of the Adventure). It holds no state of its own; the review model keeps it.
///
/// What the import took from the library stays as it is: it is not deleted, moved or added to, and in an Adventure the
/// library had only the entries the import added or pointed anew are changed (`changeableEntryIds`).
@MainActor
struct AdventurePdfReviewController {
    let root: AdventureRootModel
    /// What the import took from the library: nothing here deletes it.
    var reuse = ImportReuse()
    /// The links of a library Adventure the import pointed anew.
    var repointedLinks: [AdventureRepointedLink] = []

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

    // MARK: - Discard

    /// Deletes everything the import made: its Photos, Maps, Characters and Tables (with the Photos that belong to them), the
    /// Adventure, and the folders the import made for them once they are empty.
    /// - Parameter pdfName: the name of the PDF: the folders the import and the review make are named like it, and only such a
    ///   folder is deleted when it is empty. A folder the user made or moved items into stays. Without a name every emptied
    ///   folder is deleted.
    func discard(_ items: [AdventureReviewItem], adventureId: UUID, pdfName: String? = nil) async {
        var folders: [(root: any ItemRootControllable, id: UUID)] = []
        func noteFolder(of itemId: UUID, in itemRoot: any ItemRootControllable) {
            guard let parentId = itemRoot.itemControllable.itemSync(for: itemId)?.parentId,
                  !folders.contains(where: { $0.id == parentId }) else { return }
            folders.append((itemRoot, parentId))
        }
        // The links of a library Adventure go back to what they were before anything is deleted.
        var madeIds = Set(items.compactMap(\.itemId) + items.compactMap(\.photoId)).filter { !reuse.keeps($0) }
        madeIds.formUnion(repointedLinks.map(\.newItemId))
        restore(repointedLinks, adventureId: adventureId, importIds: madeIds)
        for item in items where item.kind != .entry {
            if let itemId = item.itemId, let itemRoot = itemRoot(of: item.kind) {
                if !reuse.keeps(itemId) { noteFolder(of: itemId, in: itemRoot) }
                await remove(itemId, from: itemRoot)
            }
            if let photoId = item.photoId {
                if !reuse.keeps(photoId) { noteFolder(of: photoId, in: root.photoRoot) }
                await remove(photoId, from: root.photoRoot)
            }
        }
        await remove(adventureId, from: root)
        for folder in folders {
            let controllable = folder.root.itemControllable
            guard let folderItem = controllable.itemSync(for: folder.id),
                  !controllable.itemDataModel.items.contains(where: { controllable.itemSync(for: $0)?.parentId == folder.id }) else { continue }
            if let pdfName {
                let madeNames = [pdfName.trimmingCharacters(in: .whitespacesAndNewlines), String(localized: "Items from PDF", bundle: .module)]
                guard madeNames.contains(folderItem.name.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
            }
            await folder.root.editControllable.delete(itemId: folder.id)
        }
    }

    // MARK: - Delete

    /// Deletes an item the import made. One the library had before stays, and loses only what the import added to it.
    func remove(_ itemId: UUID, from itemRoot: any ItemRootControllable) async {
        if reuse.keeps(itemId) {
            await itemRoot.itemControllable.removeImportAdditions(reuse.origin(of: itemId).additions)
        } else {
            await itemRoot.editControllable.delete(itemId: itemId)
        }
    }

    /// Deletes the item. A Photo, Map, Character or Table is deleted with the Photo that belongs to it, its link is taken out
    /// of the Adventure, and the text of the PDF that went into it comes back as text of the Adventure (`restoresText`).
    func delete(_ item: AdventureReviewItem, adventureId: UUID, restoresText: Bool = true) async {
        switch item.kind {
        case .entry:
            guard let entryId = item.entryId else { return }
            changeEntries(of: adventureId) { entries in entries.removeAll { $0.id == entryId } }
        default:
            if let itemId = item.itemId, let itemRoot = itemRoot(of: item.kind) {
                restore(repointedLinks.filter { $0.newItemId == itemId }, adventureId: adventureId, importIds: [itemId])
                await remove(itemId, from: itemRoot)
            }
            if let photoId = item.photoId {
                await remove(photoId, from: root.photoRoot)
            }
            let restores = restoresText && item.kind != .photo
            takeOut(item, adventureId: adventureId, restoring: restores ? item.sourceText : "")
        }
    }

    // MARK: - Change the type

    /// What an item can be made into.
    enum Retype: Sendable, Hashable {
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
        /// A Photo was given to an existing Character or Map of the review: the Photo is gone as an item of its own, and this
        /// item, with the Photo, takes its place.
        case assigned(AdventureReviewItem)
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

    /// What an item of `kind` is now, in the terms of `retypes(of:)`: the text of an entry is text of the Adventure.
    static func type(of kind: AdventureReviewItem.Kind) -> Retype {
        switch kind {
        case .photo: .photo
        case .map: .map
        case .character: .character
        case .table: .table
        case .entry: .text
        }
    }

    /// The segments of the type control of a row: the type the item has now and the ones it can be made into, in a fixed order
    /// so that a segment does not move when it is chosen. A picture is an Adventure picture (a Photo), a Character or a Map.
    static func choices(of kind: AdventureReviewItem.Kind, hasPhoto: Bool = true) -> [Retype] {
        switch kind {
        case .photo: [.photo, .character, .map]
        // A Map made from text has no background that could become a Photo.
        case .map: hasPhoto ? [.photo, .map, .text] : [.map, .text]
        case .character: [.character, .text]
        case .table: [.table, .text]
        case .entry: [.text, .table, .character, .map]
        }
    }

    // MARK: - The text of an entry for a Map, Table or Character

    /// Where the text of an entry goes: a Map, Table or Character the import made (the id of its `AdventureReviewItem`), which
    /// gets it as a new entry, or a new Map, Table or Character with the title of the text and the text as its entry.
    enum TextDestination: Hashable, Sendable {
        case existing(UUID)
        case new
    }

    /// The Maps, Tables or Characters of `items` the text of an entry can be added to.
    static func textTargets(for target: Retype, in items: [AdventureReviewItem]) -> [AdventureReviewItem] {
        let kind: AdventureReviewItem.Kind
        switch target {
        case .map: kind = .map
        case .table: kind = .table
        case .character: kind = .character
        case .photo, .text: return []
        }
        return items.filter { $0.kind == kind && $0.itemId != nil }
    }

    /// Adds the text of the entry `item` as a new entry of `target` (named like the entry). The entry of the Adventure keeps a
    /// link to `target` instead of the text, and `target` keeps the text, to give it back when `target` is deleted.
    /// - Returns: `.assigned` with `target` changed, in place of `item`.
    func appendText(of item: AdventureReviewItem, to target: AdventureReviewItem, adventureId: UUID) -> RetypeOutcome {
        guard item.kind == .entry, let entryId = item.entryId, let entry = entry(of: item, adventureId: adventureId),
              let targetId = target.itemId, !reuse.keeps(targetId), let module = Self.module(of: target.kind),
              target.kind != .photo, target.kind != .entry,
              let editable = itemRoot(of: target.kind)?.editControllable as? any EntryDataEditable else { return .failed(Self.missing) }
        let link = target.link ?? LinkBuilder.markdown(name: target.name, module: module, itemId: targetId)
        // A link to the target in the text (the Photo's link became the Map's) is no part of what moves into it.
        let stripped = Self.removing(link, from: entry.content)
        let text = stripped.isEmpty ? entry.content : stripped
        guard let newEntryId = editable.insertEntry(itemId: targetId, name: entry.name, content: text, position: .end, forceSave: true) else {
            return .failed(Self.missing)
        }
        setContent(of: entryId, to: link, adventureId: adventureId)
        var updated = target
        updated.link = link
        updated.areas += item.areas
        // The new entry is marked by the place the text was found at, when it is selected.
        updated.entryAreas[newEntryId] = item.areas
        updated.sourceText = [target.sourceText, text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return .assigned(updated)
    }

    /// Makes `item` an item of another type. A Photo becomes a Map (its background, no rooms), a Map becomes a Photo (its rooms
    /// become text of the Adventure), a Map, Table or Character text of the Adventure; the text of an entry becomes a new Map,
    /// Table or Character named like the entry, with one entry of its own that has the name and the text of the entry of the
    /// Adventure, which keeps the link instead of the text. What is made is described in `language`, the language of the PDF
    /// when it is `nil`.
    func retype(
        _ item: AdventureReviewItem, to target: Retype, adventureId: UUID, pdfId: UUID, language: OutputLanguage? = nil,
        templateId: UUID? = nil, pdfName: String = "", items: [AdventureReviewItem] = []
    ) async -> RetypeOutcome {
        switch (item.kind, target) {
        case (.photo, .map):
            guard let photoId = item.itemId else { return .failed(Self.missing) }
            // The Photo stays as the background of the Map.
            let mapId = await root.mapRoot.addMap(named: item.name, photoId: photoId)
            await file(mapId, as: .map, among: items, pdfName: pdfName)
            var map = AdventureReviewItem(kind: .map, itemId: mapId, name: item.name, page: item.page, areas: item.areas, photoId: photoId)
            map.link = LinkBuilder.markdown(name: item.name, module: .map, itemId: mapId)
            if let old = item.link {
                replaceLink(old, with: map.link ?? old, adventureId: adventureId)
            } else {
                addLinkEntry(map.link, named: item.name, adventureId: adventureId)
            }
            await describe(.map, id: mapId, page: item.page, pdfName: pdfName, language: language)
            return .replaced([map])
        case (.map, .photo):
            guard let mapId = item.itemId, let photoId = item.photoId else { return .failed(Self.missing) }
            // The Photo is the Map's background and stays; the Map and its rooms go.
            await remove(mapId, from: root.mapRoot)
            var photo = AdventureReviewItem(kind: .photo, itemId: photoId, name: item.name, page: item.page, areas: item.areas)
            photo.link = LinkBuilder.markdown(name: item.name, module: .photo, itemId: photoId)
            if let old = item.link {
                replaceLink(old, with: photo.link ?? old, adventureId: adventureId)
            } else {
                addLinkEntry(photo.link, named: item.name, adventureId: adventureId)
            }
            if !item.sourceText.isEmpty {
                // The key text goes back where the Map was in the Adventure: behind the entry that holds the link now.
                let changeable = changeableEntryIds(of: adventureId)
                changeEntries(of: adventureId) { entries in
                    let restored = AdventureEntryModel(id: UUID(), name: item.name, content: item.sourceText)
                    if let link = photo.link, let index = entries.lastIndex(where: {
                        $0.content.contains(link) && changeable?.contains($0.id) ?? true
                    }) {
                        entries.insert(restored, at: index + 1)
                    } else if changeable == nil {
                        entries.append(restored)
                    }
                }
            }
            return .replaced([photo])
        case (.map, .text), (.table, .text), (.character, .text):
            await delete(item, adventureId: adventureId, restoresText: true)
            return .removed
        case (.entry, .table):
            return await entryAsNewItem(item, as: .table, adventureId: adventureId, pdfName: pdfName, language: language, items: items)
        case (.entry, .character):
            return await entryAsNewItem(item, as: .character, adventureId: adventureId, pdfName: pdfName, language: language, items: items)
        case (.entry, .map):
            return await entryAsNewItem(item, as: .map, adventureId: adventureId, pdfName: pdfName, language: language, items: items)
        default:
            return .failed(Self.missing)
        }
    }

    // MARK: - Folder of the PDF

    /// Puts an item the review made into the folder of its type that the import made for the PDF (named like the PDF), so it is
    /// where the other Maps, Characters and Tables of the import are. The folder is the one the other items of the import of
    /// that type are in; when they are in none (the import made one item of the type, which is not put in a folder) a new
    /// folder named like the PDF takes them and the new item. What the library had stays where the user put it.
    /// - Parameter items: the items of the review, for the folder the import made.
    func file(_ itemId: UUID, as kind: AdventureReviewItem.Kind, among items: [AdventureReviewItem], pdfName: String) async {
        guard kind != .entry, let itemRoot = itemRoot(of: kind) else { return }
        let itemControllable = itemRoot.itemControllable
        let siblings = items.compactMap { $0.kind == kind ? $0.itemId : nil }
            .filter { $0 != itemId && !reuse.keeps($0) && itemControllable.itemSync(for: $0) != nil }
        for siblingId in siblings {
            if let parentId = itemControllable.itemSync(for: siblingId)?.parentId, itemControllable.itemSync(for: parentId) != nil {
                itemRoot.editControllable.addItem(itemId: itemId, parentId: parentId)
                return
            }
        }
        let trimmed = pdfName.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderId = await itemControllable.addNew(type: .folder)
        itemRoot.editControllable.reset(
            name: trimmed.isEmpty ? String(localized: "Items from PDF", bundle: .module) : trimmed,
            description: nil, tags: nil, itemId: folderId, forceSave: true
        )
        for id in siblings + [itemId] {
            itemRoot.editControllable.addItem(itemId: id, parentId: folderId)
        }
    }

    static var missing: String {
        String(localized: "This item cannot be changed.", bundle: .module)
    }

    /// The text of the entry `item` as a new Map, Table or Character: named like the entry, with one entry of its own that has the
    /// name and the text of the entry of the Adventure. The entry of the Adventure keeps a link to the new item instead of the
    /// text, and the item keeps the text, to give it back when it is deleted. The new item is described ("Extract Information").
    private func entryAsNewItem(
        _ item: AdventureReviewItem, as kind: AdventureReviewItem.Kind, adventureId: UUID, pdfName: String, language: OutputLanguage?,
        items: [AdventureReviewItem]
    ) async -> RetypeOutcome {
        guard let entry = entry(of: item, adventureId: adventureId), let entryId = item.entryId,
              let module = Self.module(of: kind), let itemRoot = itemRoot(of: kind),
              let editable = itemRoot.editControllable as? any EntryDataEditable else { return .failed(Self.missing) }
        let itemId: UUID
        switch kind {
        case .map: itemId = root.mapRoot.addMap(named: entry.name)
        case .table: itemId = root.tableRoot.addTable(named: entry.name)
        case .character: itemId = root.characterRoot.addCharacter(named: entry.name)
        case .photo, .entry: return .failed(Self.missing)
        }
        await file(itemId, as: kind, among: items, pdfName: pdfName)
        guard let newEntryId = editable.insertEntry(itemId: itemId, name: entry.name, content: entry.content, position: .end, forceSave: true) else {
            await itemRoot.editControllable.delete(itemId: itemId)
            return .failed(Self.missing)
        }
        let link = LinkBuilder.markdown(name: entry.name, module: module, itemId: itemId)
        setContent(of: entryId, to: link, adventureId: adventureId)
        if kind == .table {
            await ImportedSummaryExtractor.run(
                [root.tableRoot.summaryGroup(ofTables: [(itemId, item.page)])], pdfName: pdfName, language: language ?? .forCurrentLocale()
            )
        } else {
            await describe(kind, id: itemId, page: item.page, pdfName: pdfName, language: language)
        }
        var made = AdventureReviewItem(
            kind: kind, itemId: itemId, name: entry.name, page: item.page, areas: item.areas, link: link, sourceText: entry.content
        )
        // The entry of the new item is marked by the place the text was found at, when it is selected.
        made.entryAreas[newEntryId] = item.areas
        return .replaced([made])
    }

    func setContent(of entryId: UUID, to content: String, adventureId: UUID) {
        changeEntries(of: adventureId) { entries in
            if let index = entries.firstIndex(where: { $0.id == entryId }) { entries[index].content = content }
        }
    }

    // MARK: - Entries of the Adventure

    /// The entries of the Adventure the review may change: `nil` for all of them, in an Adventure the import made. In one the
    /// library had only the entries the import added or whose links it pointed anew.
    func changeableEntryIds(of adventureId: UUID) -> Set<UUID>? {
        guard reuse.keeps(adventureId) else { return nil }
        return Set(reuse.origin(of: adventureId).additions.compactMap(\.entryId)).union(repointedLinks.map(\.entryId))
    }

    /// Whether the item a link of `module` points to no longer exists (deleted, or in the Trash). `false` for a link to a
    /// module the review does not know.
    func isGone(_ itemId: UUID, module: NetworkModules) -> Bool {
        guard let kind = Self.kind(of: module), let itemRoot = itemRoot(of: kind) else { return false }
        guard let target = itemRoot.itemControllable.itemSync(for: itemId, noGame: true) else { return true }
        return target.isHidden
    }

    /// Puts the links `records` pointed anew back to what they were. Where the review changed such a link meanwhile (a Map
    /// made a Photo), the link to an item of the import that stands there now is replaced.
    private func restore(_ records: [AdventureRepointedLink], adventureId: UUID, importIds: Set<UUID>) {
        guard !records.isEmpty else { return }
        changeEntries(of: adventureId) { entries in
            for record in records {
                guard let index = entries.firstIndex(where: { $0.id == record.entryId }) else { continue }
                let content = entries[index].content
                let current = Self.link(matching: record.newLink, in: content)
                    ?? LinkReplaceController.links(for: content).first { importIds.contains($0.itemId) }?.originalMarkDown
                guard let current, let range = content.range(of: current) else { continue }
                entries[index].content = content.replacingCharacters(in: range, with: record.oldLink)
            }
        }
    }

    /// Takes `item`'s link out of the entries. Where that leaves an entry empty it is removed, or holds `text` instead; where
    /// the entry has more, `text` is added after it. Without a link in any entry `text` is a new entry, but not in an
    /// Adventure the library had: what stood there before the import is still there.
    func takeOut(_ item: AdventureReviewItem, adventureId: UUID, restoring text: String) {
        let changeable = changeableEntryIds(of: adventureId)
        changeEntries(of: adventureId) { entries in
            var restored = text.isEmpty
            if let importedLink = item.link {
                for index in entries.indices.reversed() where changeable?.contains(entries[index].id) ?? true {
                    // The link as it is in the text now: the editor may have renamed the item since the import.
                    guard let link = Self.link(matching: importedLink, in: entries[index].content) else { continue }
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
            if !restored, changeable == nil {
                entries.append(AdventureEntryModel(id: UUID(), name: item.name, content: text))
            }
        }
    }

    /// Writes `link` as an entry of the Adventure named `name`, unless an entry holds it already. An Adventure the library
    /// had gets none.
    func addLinkEntry(_ link: String?, named name: String, adventureId: UUID) {
        guard let link, changeableEntryIds(of: adventureId) == nil else { return }
        changeEntries(of: adventureId) { entries in
            guard !entries.contains(where: { $0.content.contains(link) }) else { return }
            entries.append(AdventureEntryModel(id: UUID(), name: name, content: link))
        }
    }

    func replaceLink(_ link: String, with replacement: String, adventureId: UUID) {
        let changeable = changeableEntryIds(of: adventureId)
        changeEntries(of: adventureId) { entries in
            for index in entries.indices where changeable?.contains(entries[index].id) ?? true {
                guard let current = Self.link(matching: link, in: entries[index].content) else { continue }
                entries[index].content = entries[index].content.replacingOccurrences(of: current, with: replacement)
            }
        }
    }

    /// The link in `content` that points where `link` points, with the label it has now: a renamed item keeps its address but
    /// not the text of its label. `nil` when `content` has no such link.
    static func link(matching link: String, in content: String) -> String? {
        if content.contains(link) { return link }
        // "[label](address)": the address, with the item's id in it, does not change when the item is renamed.
        guard let split = link.range(of: "](", options: .backwards) else { return nil }
        let tail = String(link[split.lowerBound...])
        var searchStart = content.startIndex
        while let found = content.range(of: tail, range: searchStart..<content.endIndex) {
            // Back to the "[" that opens the label (a "[" inside the label is escaped by a backslash).
            var open = found.lowerBound
            while open > content.startIndex {
                let before = content.index(before: open)
                if content[before] == "[", before == content.startIndex || content[content.index(before: before)] != "\\" {
                    return String(content[before..<found.upperBound])
                }
                if content[before] == "\n" { break }
                open = before
            }
            searchStart = found.upperBound
        }
        return nil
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
    ///
    /// The Adventure is open in its editor while the review runs, and the editor shows a materialized copy of it (the sheet
    /// models and the text of their rows) that only learns of a change made through the editor. A change made here goes
    /// around the editor, so the link register follows it and the live sheets are reconciled with the saved entries;
    /// without that the editor keeps showing (and, on the next edit, saving) the entries as they were before the review changed
    /// their links.
    func changeEntries(of adventureId: UUID, _ change: (inout [AdventureEntryModel]) -> Void) {
        guard let original = root.itemController.itemSync(for: adventureId, noGame: true) else { return }
        var entries = original.entries
        change(&entries)
        guard entries != original.entries else { return }
        let copy = original.copy()
        copy.entries = entries
        root.editController.updateLinkRegister(to: copy, from: original)
        root.itemController.replace(model: copy, isInsert: false, forceSave: true)
        let editorModel = root.editController.editorModel
        editorModel.sheetRootModel?.updateFromRoot()
        editorModel.gameSheetRootModel?.updateFromRoot()
    }

    func entry(of item: AdventureReviewItem, adventureId: UUID) -> AdventureEntryModel? {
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
