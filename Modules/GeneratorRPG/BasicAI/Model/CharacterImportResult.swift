// @copyright André Trettin

import Foundation

/// What reading a sheet gave, before anything is saved.
public struct CharacterImportResult: Sendable, Equatable {
    public init(sections: [Section], pendingDice: [PendingDice], failedSections: [String], lastFailure: String) {
        self.sections = sections
        self.pendingDice = pendingDice
        self.failedSections = failedSections
        self.lastFailure = lastFailure
    }

    public struct Entry: Sendable, Equatable {
        public init(name: String, kind: CharacterTemplate.ValueKind, value: String, diceId: UUID?, isExtra: Bool) {
            self.name = name
            self.kind = kind
            self.value = value
            self.diceId = diceId
            self.isExtra = isExtra
        }

        public let name: String
        public let kind: CharacterTemplate.ValueKind
        public let value: String
        /// A dice item, existing or one of `pendingDice`.
        public let diceId: UUID?
        /// The sheet has this value, the template has no entry for it.
        public let isExtra: Bool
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
    /// Titles of the sections that could not be read, with the model's message of the last failure.
    public let failedSections: [String]
    public let lastFailure: String

    /// The values as the flat lines the character summary reads: group titles stand alone.
    public var sheetLines: [(name: String, content: String)] {
        sections.flatMap { section -> [(name: String, content: String)] in
            var lines: [(name: String, content: String)] = []
            if !section.title.isEmpty {
                lines.append((name: section.title, content: ""))
            }
            for entry in section.entries {
                lines.append((name: entry.name, content: CharacterImportVerifier.labelsOnly(entry.value)))
            }
            return lines
        }
    }

    public var entryCount: Int { sections.reduce(0) { $0 + $1.entries.count } }
}

/// Where an import is, for the progress screen.
public struct CharacterPdfImportProgress: Sendable, Equatable {
    public init(completedRequests: Int, totalRequests: Int, sectionTitle: String) {
        self.completedRequests = completedRequests
        self.totalRequests = totalRequests
        self.sectionTitle = sectionTitle
    }

    public let completedRequests: Int
    public let totalRequests: Int
    public let sectionTitle: String
}
