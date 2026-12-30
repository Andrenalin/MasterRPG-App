// @copyright André Trettin

import Foundation

/// What a PDF import did with one thing it read.
public enum ImportOrigin: Sendable, Equatable {
    /// A new item was made.
    case made
    /// An item of this name that has it all was in the library: nothing was made.
    case reused
    /// The item of this name in the library got what it lacked.
    case merged(added: [ImportAddition])

    /// The import made the item: only such an item is filed, described and deleted with the import.
    public var isMade: Bool { self == .made }

    public var additions: [ImportAddition] {
        if case let .merged(added) = self { added } else { [] }
    }
}

/// What an import added to an item of the library, so that it can be taken out again.
public struct ImportAddition: Sendable, Equatable {
    public init(itemId: UUID, entryId: UUID?) {
        self.itemId = itemId
        self.entryId = entryId
    }

    /// The item that got the entry: the merged one, or a group of it.
    public var itemId: UUID
    /// `nil` when the whole item was made for the addition (a new group of a Character).
    public var entryId: UUID?
}

/// The items of the library an import used instead of making its own: the import never deletes them.
public struct ImportReuse: Sendable, Equatable {
    public init() {}

    private var origins: [UUID: ImportOrigin] = [:]

    /// An item the import made is not kept: recording it changes nothing.
    public mutating func record(_ itemId: UUID, _ origin: ImportOrigin) {
        guard !origin.isMade else { return }
        // Two things of one PDF can stand for one item: what both added stays known.
        if let before = origins[itemId], !before.additions.isEmpty {
            origins[itemId] = .merged(added: before.additions + origin.additions)
        } else {
            origins[itemId] = origin
        }
    }

    public func origin(of itemId: UUID) -> ImportOrigin {
        origins[itemId] ?? .made
    }

    /// The item was in the library before the import.
    public func keeps(_ itemId: UUID) -> Bool {
        origins[itemId] != nil
    }
}

/// The parts of an item that tell whether the library has it already. Its description and tags are not part of it: an
/// import writes them anew each time.
public struct ImportContent: Sendable, Equatable {
    public struct Entry: Sendable, Hashable {
        public init(name: String, text: String = "") {
            self.name = ImportMatcher.normalizedName(name)
            self.text = ImportMatcher.normalizedText(text)
        }

        public let name: String
        public let text: String
    }

    public init(kind: String = "", entries: [Entry]) {
        self.kind = kind
        self.entries = entries
    }

    /// Two items of one name are only one thing when this is equal: the die of a table, the picture of a map.
    public let kind: String
    public let entries: [Entry]

    fileprivate var sorted: [Entry] {
        entries.sorted { ($0.name, $0.text) < ($1.name, $1.text) }
    }
}

public enum ImportMatch: Sendable, Equatable {
    case none
    case equal(UUID)
    /// The item to add to, and the places in the new entries of the ones it lacks. None lacking: its entries have the
    /// same names with other texts, and it keeps them.
    case differs(UUID, missing: [Int])
}

public enum ImportMatcher {
    /// Which of the items of the same name (`candidates`) is the new one.
    /// - Parameter mayMerge: `false` for a made-up name ("Table on page 5"), which says nothing about what the item is.
    ///   Items are also only merged when they share an entry name, so two things that happen to share a name stay apart.
    /// - Parameter minimumAgreement: where the entry names say nothing about what the item is (roll keys, the fields of a
    ///   character sheet), more than this share of the entries both have must read the same. 0: the names are enough.
    /// - Parameter namesAreRolls: the entry names are the roll keys of a dice table: nothing is added whose rolls the old item
    ///   has already.
    public static func match(
        _ new: ImportContent, among candidates: [(id: UUID, content: ImportContent)], mayMerge: Bool,
        minimumAgreement: Double = 0, namesAreRolls: Bool = false
    ) -> ImportMatch {
        let sameKind = candidates.filter { $0.content.kind == new.kind }
        let sorted = new.sorted
        if let equal = sameKind.first(where: { $0.content.sorted == sorted }) { return .equal(equal.id) }
        guard mayMerge else { return .none }
        let names = Set(new.entries.map(\.name))
        let close = sameKind
            .filter { candidate in candidate.content.entries.contains { names.contains($0.name) } }
            .filter { minimumAgreement <= 0 || agreement(of: new, with: $0.content) > minimumAgreement }
            .map { (id: $0.id, content: $0.content, missing: missing(of: new, in: $0.content)) }
            .filter { close in !namesAreRolls || !overlaps(close.missing.map { new.entries[$0] }, close.content.entries) }
        guard let best = close.min(by: { $0.missing.count < $1.missing.count }) else { return .none }
        return .differs(best.id, missing: best.missing)
    }

    /// The share of the entries that have a text in both items, by name, that read the same (without case). 0 when there is
    /// none to compare.
    private static func agreement(of new: ImportContent, with old: ImportContent) -> Double {
        func texts(_ content: ImportContent) -> [String: [String]] {
            content.entries.reduce(into: [:]) { result, entry in
                if !entry.text.isEmpty { result[entry.name, default: []].append(entry.text.lowercased()) }
            }
        }
        let newTexts = texts(new)
        let oldTexts = texts(old)
        var compared = 0
        var same = 0
        for (name, texts) in newTexts {
            guard let others = oldTexts[name] else { continue }
            compared += min(texts.count, others.count)
            var left = others.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            for text in texts where left[text, default: 0] > 0 {
                same += 1
                left[text, default: 0] -= 1
            }
        }
        return compared > 0 ? Double(same) / Double(compared) : 0
    }

    /// An entry to add has a roll the old item has already: appended behind it, the first match would hide it.
    private static func overlaps(_ added: [ImportContent.Entry], _ old: [ImportContent.Entry]) -> Bool {
        let taken = old.compactMap { TableRollRange.selectorRange(for: $0.name) }
        return added.contains { entry in
            guard let range = TableRollRange.selectorRange(for: entry.name) else { return false }
            return taken.contains { $0.overlaps(range) }
        }
    }

    /// The places of the entries of `new` that `old` lacks, by name: a name `old` has twice covers two entries.
    private static func missing(of new: ImportContent, in old: ImportContent) -> [Int] {
        var left = old.entries.reduce(into: [String: Int]()) { $0[$1.name, default: 0] += 1 }
        return new.entries.indices.filter { index in
            let name = new.entries[index].name
            guard left[name, default: 0] > 0 else { return true }
            left[name, default: 0] -= 1
            return false
        }
    }

    /// Without case, extra spaces and the number a step has in front ("3. Volk wählen").
    public static func normalizedName(_ name: String) -> String {
        normalizedText(name).lowercased().replacing(#/^\d+\.\s+/#, with: "")
    }

    @MainActor private static let normalizedNames = NSCache<NSString, NSString>()

    /// `normalizedName(_:)`, kept: an import compares every name of the library with each thing it brings.
    @MainActor static func cachedName(_ name: String) -> String {
        if let cached = normalizedNames.object(forKey: name as NSString) {
            return cached as String
        }
        let normalized = normalizedName(name)
        normalizedNames.setObject(normalized as NSString, forKey: name as NSString)
        return normalized
    }

    /// Without extra spaces and without the targets of the links: the ids in them differ between two imports.
    public static func normalizedText(_ text: String) -> String {
        text.replacing(#/\]\(RPG:\/\/[^)]*\)/#, with: "]")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

public extension ItemControllable {
    /// The items of the library named `name` that a PDF import may use instead of making its own: no folder, nothing in
    /// the Trash, none of `excluding` (what this import made or uses already).
    @MainActor
    func importCandidates(named name: String, excluding: Set<UUID>) -> [Model] {
        let wanted = ImportMatcher.normalizedName(name)
        guard !wanted.isEmpty else { return [] }
        return itemDataModel.items.compactMap { id in
            guard !excluding.contains(id), ImportMatcher.cachedName(nameSync(itemId: id)) == wanted,
                  let model = itemSync(for: id, noGame: true), !model.isFolder, !model.isHidden else { return nil }
            return model
        }
    }

    /// Appends the entries of an import to the item of the library that stands for the new one.
    /// - Returns: what was added.
    @MainActor
    func addImportedEntries(_ entries: [Model.Entry], to itemId: UUID) -> [ImportAddition] {
        guard !entries.isEmpty, let model = itemSync(for: itemId, noGame: true)?.copy() else { return [] }
        model.entries += entries
        replaceImportedModel(model: model, isInsert: false, forceSave: true)
        return entries.map { ImportAddition(itemId: itemId, entryId: $0.childId) }
    }

    /// Takes what an import added to the items of the library out again.
    @MainActor
    func removeImportAdditions(_ additions: [ImportAddition]) async {
        var hasChangedItems = false
        for (itemId, additions) in Dictionary(grouping: additions, by: \.itemId) {
            if additions.contains(where: { $0.entryId == nil }) {
                // A group made for a merge: its links were registered when it was made.
                if let group = itemSync(for: itemId, noGame: true) {
                    linkRegisterController.deregister(links: group.linkRegisterModels)
                }
                await delete(itemId: itemId)
                continue
            }
            guard let model = itemSync(for: itemId, noGame: true)?.copy() else { continue }
            let entryIds = Set(additions.compactMap(\.entryId))
            model.entries.removeAll { entryIds.contains($0.childId) }
            replaceImportedModel(model: model, isInsert: false, forceSave: true)
            hasChangedItems = true
        }
        if hasChangedItems {
            await save()
        }
    }
}
