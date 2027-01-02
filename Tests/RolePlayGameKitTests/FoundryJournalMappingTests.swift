// @copyright André Trettin

import AdventureRPG
import CoreRPG
import Foundation
import TableRPG
import Testing

@testable import RolePlayGameKit

/// Journals, chat, card decks, combats and macros of a Foundry world.
@MainActor
@Suite("Foundry VTT journal and chat mapping")
struct FoundryJournalMappingTests {
    private func document(
        _ id: String, _ type: FoundryDocumentType, name: String, html: String? = nil,
        embedded: [FoundryDocument] = [], raw: [String: FoundryJSONValue] = [:]
    ) -> FoundryDocument {
        FoundryDocument(
            id: id, documentId: id, documentType: type, subtype: nil, name: name, folderId: nil, sort: 0, imagePath: nil,
            descriptionHTML: html, parentId: nil, embeddedDocuments: embedded, references: [], unknownFieldNames: [], rawData: .object(raw)
        )
    }

    private func map(_ documents: [FoundryDocument], categories: Set<FoundryImportCategory>) async throws -> FoundryMappedImport {
        let package = FoundryVTTImportPackage(
            kind: .world, manifestPath: nil, manifest: nil,
            collections: [FoundryDocumentCollection(
                id: "world", name: "world", label: "World", sourcePath: "data/world",
                declaredDocumentType: documents.first?.documentType ?? .journalEntry, documents: documents, folders: []
            )],
            resources: [FoundryPackageResource(logicalPath: "art/gate.png", packagePath: nil, location: .packaged, byteCount: 4, sha256: nil)],
            diagnostics: [],
            statistics: FoundryVTTImportStatistics(
                collectionCount: 1, topLevelDocumentCount: documents.count, embeddedDocumentCount: 0, folderCount: 0,
                unknownFieldCount: 0, documentCounts: [:]
            )
        )
        return try await FoundryVTTDomainMapper().map(
            package: package, sourceUrl: URL(filePath: "/tmp/world.json"),
            sourceScopeId: try #require(UUID(uuidString: "5C0B1A57-3F3E-4D0B-9B52-0E3B8F6F2A15")),
            selectedCategories: categories, resourceLoader: { _ in Data() }
        )
    }

    private func adventures(_ mapped: FoundryMappedImport) -> [AdventureModel] {
        mapped.batch.items.compactMap { $0.module == .adventure ? $0.model as? AdventureModel : nil }
    }

    @Test("Every page of a journal becomes an entry, its picture linked")
    func journalWithPages() async throws {
        let gate = document("p1", .journalEntryPage, name: "The Gate", html: "<p>The gate <b>creaks</b>.</p>", raw: ["src": .string("art/gate.png")])
        let hall = document("p2", .journalEntryPage, name: "The Hall", html: "<p>Dark.</p><script>alert(1)</script>")
        let journal = document("j1", .journalEntry, name: "Crypt Notes", embedded: [gate, hall])

        let mapped = try await map([journal], categories: [.journals, .assets])

        let adventure = try #require(adventures(mapped).first { $0.name == "Crypt Notes" })
        #expect(adventure.category == .adventure)
        #expect(adventure.entries.map(\.name) == ["The Gate", "The Hall"])
        let first = try #require(adventure.entries.first?.content)
        #expect(first.contains("creaks"))
        #expect(!first.contains("<b>"))
        let photo = try #require(mapped.batch.items.first { $0.module == .photo && $0.attachment != nil })
        #expect(first.contains(photo.id.uuidString))
        #expect(adventure.entries.last?.content.contains("alert") == false)
    }

    @Test("A journal without pages keeps its own text as its one entry")
    func journalWithoutPages() async throws {
        let journal = document("j2", .journalEntry, name: "Rumours", html: "<p>The miller lies.</p>")

        let adventure = try #require(adventures(try await map([journal], categories: [.journals])).first)

        #expect(adventure.entries.map(\.name) == ["Rumours"])
        #expect(adventure.entries.first?.content.contains("The miller lies.") == true)
    }

    @Test("Chat messages become one transcript, and only when chosen")
    func chat() async throws {
        let message = document("m1", .chatMessage, name: "message", raw: [
            "speaker": .object(["alias": .string("Mira")]),
            "timestamp": .integer(1_700_000_000_000),
            "content": .string("<p>I open the chest.</p>")
        ])

        let without = try await map([message], categories: [.journals])
        #expect(adventures(without).isEmpty)

        let transcript = try #require(adventures(try await map([message], categories: [.chat])).first)
        #expect(transcript.name.hasPrefix("World"))
        #expect(transcript.tags.contains("Private import"))
        let entry = try #require(transcript.entries.first)
        #expect(entry.name.hasPrefix("Mira – "))
        #expect(entry.content.contains("I open the chest."))
    }

    @Test("A card deck becomes a Table with one entry per card and its state")
    func cards() async throws {
        let ace = document("c1", .card, name: "Ace", html: "<p>Luck.</p>", raw: ["drawn": .bool(true), "sort": .integer(3)])
        let deck = document("d1", .cards, name: "Fate", embedded: [ace])

        let mapped = try await map([deck], categories: [.cards])

        let table = try #require(mapped.batch.items.first { $0.module == .table }?.model as? TableModel)
        #expect(table.name == "Fate")
        #expect(table.entries.map(\.name) == ["Ace"])
        let content = try #require(table.entries.first?.content)
        #expect(content.contains("Luck."))
        #expect(content.hasSuffix("Drawn: yes; Sort: 3"))
    }

    @Test("The picture and words of a card with faces reach its entry")
    func cardFaces() async throws {
        let face = FoundryJSONValue.object(["img": .string("art/gate.png"), "text": .string("<p>The gate opens.</p>")])
        let card = document("c1", .card, name: "Gate", raw: ["faces": .array([face]), "face": .integer(0)])
        let deck = document("d1", .cards, name: "Fate", embedded: [card])

        let mapped = try await map([deck], categories: [.cards, .assets])

        let table = try #require(mapped.batch.items.first { $0.module == .table }?.model as? TableModel)
        let content = try #require(table.entries.first?.content)
        #expect(content.contains("The gate opens."))
        #expect(content.contains("RPG://"))
    }

    @Test("A combat is kept as reference text, a macro as code that never runs")
    func combatAndMacro() async throws {
        let goblin = document("cb1", .combatant, name: "Goblin", raw: ["initiative": .integer(12), "defeated": .bool(true)])
        let combat = document("f1", .combat, name: "", embedded: [goblin])
        let macro = document("mc1", .macro, name: "Heal", raw: ["command": .string("actor.heal(```)")])

        let mapped = try await map([combat, macro], categories: [.combats, .macros])

        let fight = try #require(adventures(mapped).first { $0.name == "Combat" })
        #expect(fight.entries.first?.content == "Initiative: 12\nDefeated: yes\nHidden: no")
        let heal = try #require(adventures(mapped).first { $0.name == "Heal" })
        #expect(heal.tags.contains("Non-executable"))
        #expect(heal.entries.first?.content == "````text\nactor.heal(```)\n````")
        #expect(mapped.batch.items.contains { !$0.warnings.isEmpty })
    }
}
