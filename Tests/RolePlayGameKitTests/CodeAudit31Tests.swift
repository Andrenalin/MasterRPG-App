// @copyright André Trettin

import CoreRPG
import Foundation
import Testing
import CharacterRPG

@testable import RolePlayGameKit

@MainActor
@Suite("Code audit 31: RolePlayGameKit routing")
struct CodeAudit31RoutingTests {
    /// §5.26: an external route's `.reset` dismissed the import cover, which rolled the import back.
    @Test("An external route waits while an import holds the data-mutation token")
    func externalRouteWaitsForImport() async throws {
        let appModel = AppModel.preview
        appModel.appNavigationModel.initialRouteType = .ready
        var token: UUID?
        #expect(await awaitCondition(pollInterval: .milliseconds(20)) {
            token = appModel.beginExclusiveDataMutation()
            return token != nil
        })
        let heldToken = try #require(token)

        appModel.routeToModuleWhenReady(.map, itemId: UUID())

        #expect(appModel.pendingExternalRoute?.module == .map)
        appModel.endExclusiveDataMutation(heldToken)
        #expect(await awaitCondition { appModel.pendingExternalRoute == nil })
    }
#if os(iOS)
    /// §5.27: the split layout (iPad, regular width) has a Settings tab and no Editors tab.
    @Test("The settings route selects the Settings tab in the split layout")
    func settingsRouteInSplitLayout() {
        let appModel = AppModel.preview
        let router = WindowRouter(appModel: appModel, role: .game)
        appModel.isCompactGameWindow = false

        let actions = router.actions(for: .settings)

        #expect(actions.count == 1)
        #expect(router.actions(for: .generators(nil, nil)).isEmpty)
        appModel.isCompactGameWindow = true
        #expect(router.actions(for: .settings).count == 3)
    }
#endif
}

/// CODE_AUDIT_31 §5.47: names are text, not HTML.
@Suite("Code audit 31: Foundry names")
struct CodeAudit31FoundryNameTests {
    @Test("A name with angle brackets keeps them; entities are decoded")
    func nameKeepsAngleBrackets() {
        #expect(FoundryMappingState.inertScalarText("Potion <Greater>") == "Potion <Greater>")
        #expect(FoundryMappingState.inertScalarText("Salt &amp; Pepper") == "Salt & Pepper")
        // CODE_AUDIT_29 §6.1 still holds: script blocks and HTML markup go.
        #expect(FoundryMappingState.inertScalarText("guarded<script>leak()</script>") == "guarded")
        #expect(FoundryMappingState.inertScalarText("<b>Bold</b> name") == "Bold name")
    }
}

/// CODE_AUDIT_31 §6.1: value field names and array values formed live links.
@MainActor
@Suite("Code audit 31: Foundry inert values")
struct CodeAudit31FoundryInertValueTests {
    private static let evil = "[Click](https://evil.example)"

    @Test("A system field name and an array value stay inert")
    func valuesAreInert() async throws {
        let actorRaw: [String: FoundryJSONValue] = [
            "_id": .string("sentinel"),
            "name": .string("Sentinel"),
            "type": .string("character"),
            "system": .object([
                Self.evil: .integer(3),
                "notes": .array([.string(Self.evil)])
            ])
        ]
        let actor = FoundryDocument(
            id: "actors/sentinel", documentId: "sentinel", documentType: .actor, subtype: "character",
            name: "Sentinel", folderId: nil, sort: 0, imagePath: nil, descriptionHTML: nil, parentId: nil,
            embeddedDocuments: [], references: [], unknownFieldNames: [], rawData: .object(actorRaw)
        )
        let package = FoundryVTTImportPackage(
            kind: .world, manifestPath: nil, manifest: nil,
            collections: [FoundryDocumentCollection(
                id: "actors", name: "actors", label: "Actors", sourcePath: "data/actors",
                declaredDocumentType: .actor, documents: [actor], folders: []
            )],
            resources: [], diagnostics: [],
            statistics: FoundryVTTImportStatistics(
                collectionCount: 1, topLevelDocumentCount: 1, embeddedDocumentCount: 0, folderCount: 0,
                unknownFieldCount: 0, documentCounts: [FoundryDocumentType.actor.rawValue: 1]
            )
        )

        let mapped = try await FoundryVTTDomainMapper().map(
            package: package,
            sourceUrl: URL(filePath: "/tmp/foundry-audit31-values.json"),
            sourceScopeId: try #require(UUID(uuidString: "0B7F6B7E-3A41-4E57-9D35-2C2C8A1F0A31")),
            selectedCategories: [.actors],
            resourceLoader: { _ in Data() }
        )

        let entries = mapped.batch.items.compactMap { $0.model as? ValueModel }.flatMap(\.entries)
        let texts = entries.flatMap { [$0.name, $0.value] }.filter { $0.contains("Click") }
        #expect(texts.count >= 2, "the field name and the array value must be mapped, or the test proves nothing")
        for text in texts {
            #expect(!text.contains("]("), "\(text) forms a markdown link")
            #expect(!text.contains("://"), "\(text) forms a web link")
        }
    }
}
