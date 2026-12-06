// @copyright André Trettin

import Foundation

/// What reading a sheet gave, before anything is saved.
public struct CharacterImportResult: Sendable, Equatable {
    public init(sections: [Section], pendingDice: [PendingDice]) {
        self.sections = sections
        self.pendingDice = pendingDice
    }

    public struct Entry: Sendable, Equatable {
        public init(name: String, kind: CharacterTemplate.ValueKind, value: String, diceId: UUID?) {
            self.name = name
            self.kind = kind
            self.value = value
            self.diceId = diceId
        }

        public let name: String
        public let kind: CharacterTemplate.ValueKind
        public let value: String
        /// A dice item, existing or one of `pendingDice`.
        public let diceId: UUID?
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
