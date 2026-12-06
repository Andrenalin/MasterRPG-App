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
}

/// What the import may ask the Dice module.
@MainActor
public protocol CharacterImportDiceLookup: Sendable {
    /// The dice item with this formula, or a reserved id for a new one; `nil` when `formula` is
    /// not dice notation. Creates nothing.
    func resolveDice(formula: String) async -> CharacterDiceResolution?
}
