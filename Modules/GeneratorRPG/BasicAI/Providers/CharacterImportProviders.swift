// @copyright André Trettin

import Foundation

/// A table of the library as a link the model can put into a value.
public struct CharacterTableLink: Sendable, Equatable {
    public init(name: String, markdown: String) {
        self.name = name
        self.markdown = markdown
    }

    public let name: String
    /// `[Name](address)`, as `ItemDataAccessible.url(linkNumber:)` writes it.
    public let markdown: String
}

/// An entry of a table of the library whose name is the name of a sheet's entry, as a link.
public struct CharacterTableEntryLink: Sendable, Equatable {
    public init(tableId: UUID, tableName: String, hints: [String], entryName: String, markdown: String) {
        self.tableId = tableId
        self.tableName = tableName
        self.hints = hints
        self.entryName = entryName
        self.markdown = markdown
    }

    public let tableId: UUID
    public let tableName: String
    /// What tells tables apart besides the name: the table's tags and the names of its folders.
    public let hints: [String]
    public let entryName: String
    /// `[Entry](address)`, as `ItemDataAccessible.url(linkNumber:entryId:)` writes it.
    public let markdown: String
}

/// The question to the user when several tables of the library have the entries of one group and
/// nothing tells them apart: the reference Character, a tag or a folder would have.
public struct CharacterTableChoice: Sendable, Equatable, Identifiable {
    public struct Candidate: Sendable, Equatable, Identifiable {
        public init(id: UUID, name: String, hints: [String], matchCount: Int) {
            self.id = id
            self.name = name
            self.hints = hints
            self.matchCount = matchCount
        }

        /// The table's id.
        public let id: UUID
        public let name: String
        public let hints: [String]
        /// How many of the group's entries the table has.
        public let matchCount: Int
    }

    public init(id: UUID = UUID(), groupTitle: String, entryNames: [String], candidates: [Candidate]) {
        self.id = id
        self.groupTitle = groupTitle
        self.entryNames = entryNames
        self.candidates = candidates
    }

    public let id: UUID
    public let groupTitle: String
    public let entryNames: [String]
    public let candidates: [Candidate]
}

/// Asks the user which table (its id) a group's entries link to; `nil` for none.
public typealias CharacterTableChooser = @MainActor @Sendable (CharacterTableChoice) async -> UUID?

/// The dice a formula stands for.
public struct CharacterDiceResolution: Sendable, Equatable {
    public init(id: UUID, text: String, isExisting: Bool) {
        self.id = id
        self.text = text
        self.isExisting = isExisting
    }

    public let id: UUID
    /// The canonical notation, for example `2d6+1`.
    public let text: String
    /// A dice item of the library. Otherwise `id` is reserved and the item is created only when
    /// the import is accepted.
    public let isExisting: Bool
}

/// What the import may ask the Table module. Implemented by the Character module, which sees the
/// Table module; this module sees neither.
@MainActor
public protocol CharacterImportTableLookup: Sendable {
    /// The tables whose name or tags match `query`, best match first, at most `limit`.
    func tableLinks(matching query: String, limit: Int) async -> [CharacterTableLink]

    /// The entries of all tables whose name is one of `names` (no case, no accents).
    func entryLinks(named names: [String]) async -> [CharacterTableEntryLink]
}

extension CharacterImportTableLookup {
    public func entryLinks(named names: [String]) async -> [CharacterTableEntryLink] { [] }
}

/// What the import may ask the Dice module.
@MainActor
public protocol CharacterImportDiceLookup: Sendable {
    /// The dice item with this formula, or a reserved id for a new one; `nil` when `formula` is
    /// not dice notation. Creates nothing.
    func resolveDice(formula: String) async -> CharacterDiceResolution?
}
