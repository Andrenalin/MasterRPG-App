// @copyright André Trettin

import Foundation

/// What reading a sheet gave, before anything is saved.
public struct CharacterImportResult: Sendable, Equatable {
    public init(sections: [Section], pendingDice: [PendingDice]) {
        self.sections = sections
        self.pendingDice = pendingDice
    }

    /// A number that is calculated from other entries of the Character, as the reference
    /// Character has it: `text` with `{0}`, `{1}` … where the links to those entries go.
    public struct Formula: Sendable, Equatable {
        public init(text: String, references: [UUID]) {
            self.text = text
            self.references = references
        }

        public let text: String
        /// The ids of the entries (`Entry.id`) `{0}`, `{1}` … stand for.
        public let references: [UUID]
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        public init(
            name: String,
            kind: CharacterTemplate.ValueKind,
            value: String,
            diceId: UUID?,
            id: UUID = UUID(),
            formula: Formula? = nil
        ) {
            self.id = id
            self.name = name
            self.kind = kind
            self.value = value
            self.diceId = diceId
            self.formula = formula
        }

        /// The id the saved entry gets, so a formula can point to it.
        public let id: UUID
        /// The entry's name; a markdown link when the name is a table entry.
        public internal(set) var name: String
        public let kind: CharacterTemplate.ValueKind
        /// What the sheet says.
        public let value: String
        /// A dice item, existing or one of `pendingDice`.
        public internal(set) var diceId: UUID?
        /// Set only when the formula gives the sheet's value from the sheet's other values.
        public internal(set) var formula: Formula?
    }

    public struct Section: Sendable, Equatable, Identifiable {
        public init(id: UUID, title: String, entries: [Entry]) {
            self.id = id
            self.title = title
            self.entries = entries
        }

        public let id: UUID
        public let title: String
        public let entries: [Entry]
    }

    /// A dice item the sheet needs and the library does not have yet; the caller creates it when
    /// the result is accepted. `text` is the canonical notation the dice provider gave.
    public struct PendingDice: Sendable, Equatable {
        public init(id: UUID, text: String) {
            self.id = id
            self.text = text
        }

        public let id: UUID
        public let text: String
    }

    public let sections: [Section]
    /// Only the dice an entry of `sections` uses.
    public let pendingDice: [PendingDice]
    public var entryCount: Int { sections.reduce(0) { $0 + $1.entries.count } }
}
