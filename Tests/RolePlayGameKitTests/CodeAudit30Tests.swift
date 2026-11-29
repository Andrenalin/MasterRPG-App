// @copyright André Trettin

#if canImport(Testing)
import AdventureRPG
import CharacterRPG
import CoreRPG
import Foundation
import Testing

@testable import RolePlayGameKit

// MARK: - §6 Security

@MainActor
@Suite("Code audit 30 – Foundry names")
struct CodeAudit30FoundryNameTests {
    private static let evilName = "[Click](https://evil.example/x)"

    @Test("Imported item and entry names carry no live link (§6.1)")
    func namesAreInert() async throws {
        let mapped = try await FoundryVTTDomainMapper().map(
            package: makePackage(),
            sourceUrl: URL(filePath: "/tmp/foundry-audit30-names.json"),
            sourceScopeId: try #require(UUID(uuidString: "0B7F6B7E-3A41-4E57-9D35-2C2C8A1F0A30")),
            selectedCategories: [.adventures, .actors, .items, .rules],
            resourceLoader: { _ in Data() }
        )

        var names = mapped.batch.items.map(\.name)
        for item in mapped.batch.items {
            if let adventure = item.model as? AdventureModel {
                names += adventure.entries.map(\.name)
            } else if let value = item.model as? ValueModel {
                names += value.entries.map(\.name)
            }
        }
        let fromPackage = names.filter { $0.contains("Click") }
        #expect(fromPackage.count >= 4, "the item, the Adventure entry and the Actor's item entry must be mapped, or the test proves nothing")
        for name in fromPackage {
            #expect(!name.contains("]("), "\(name) forms a markdown link")
            #expect(!name.contains("://"), "\(name) forms a web link")
        }
    }

    private func document(
        id: String,
        type: FoundryDocumentType,
        subtype: String?,
        name: String,
        parentId: String?,
        embedded: [FoundryDocument] = []
    ) -> FoundryDocument {
        var raw: [String: FoundryJSONValue] = ["_id": .string(id), "name": .string(name)]
        if let subtype { raw["type"] = .string(subtype) }
        return FoundryDocument(
            id: "adventures/\(type.rawValue)/\(id)",
            documentId: id,
            documentType: type,
            subtype: subtype,
            name: name,
            folderId: nil,
            sort: 0,
            imagePath: nil,
            descriptionHTML: nil,
            parentId: parentId,
            embeddedDocuments: embedded,
            references: [],
            unknownFieldNames: [],
            rawData: .object(raw)
        )
    }

    private func makePackage() -> FoundryVTTImportPackage {
        let adventureId = "adventures/Adventure/crypt"
        let actorId = "adventures/Actor/sentinel"
        let carried = document(id: "dagger", type: .item, subtype: "weapon", name: Self.evilName, parentId: actorId)
        let actor = document(id: "sentinel", type: .actor, subtype: "character", name: "Sentinel", parentId: adventureId, embedded: [carried])
        let item = document(id: "sword", type: .item, subtype: "weapon", name: Self.evilName, parentId: adventureId)
        let adventure = FoundryDocument(
            id: adventureId,
            documentId: "crypt",
            documentType: .adventure,
            subtype: nil,
            name: "The Crypt",
            folderId: nil,
            sort: 0,
            imagePath: nil,
            descriptionHTML: nil,
            parentId: nil,
            embeddedDocuments: [actor, item],
            references: [],
            unknownFieldNames: [],
            rawData: .object(["_id": .string("crypt"), "name": .string("The Crypt")])
        )
        return FoundryVTTImportPackage(
            kind: .world,
            manifestPath: nil,
            manifest: nil,
            collections: [FoundryDocumentCollection(
                id: "adventures",
                name: "adventures",
                label: "Adventures",
                sourcePath: "data/adventures",
                declaredDocumentType: .adventure,
                documents: [adventure],
                folders: []
            )],
            resources: [],
            diagnostics: [],
            statistics: FoundryVTTImportStatistics(
                collectionCount: 1,
                topLevelDocumentCount: 1,
                embeddedDocumentCount: 3,
                folderCount: 0,
                unknownFieldCount: 0,
                documentCounts: [FoundryDocumentType.adventure.rawValue: 1]
            )
        )
    }
}

#endif
