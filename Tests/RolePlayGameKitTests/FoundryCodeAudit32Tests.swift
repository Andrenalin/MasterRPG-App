// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG
import TableRPG
import Testing

@testable import RolePlayGameKit

@MainActor
@Suite("Code audit 32: Foundry import")
struct FoundryCodeAudit32Tests {
    @Test("Tokens and walls are placed on the picture, without the padding of the Foundry canvas")
    func scenePadding() async throws {
        let token = document("scene.Token.a", .token, [
            "name": .string("Guard"), "x": .integer(1_000), "y": .integer(800), "width": .integer(1), "height": .integer(1),
        ])
        let wall = document("scene.Wall.a", .wall, [
            "c": .array([.integer(1_000), .integer(800), .integer(1_100), .integer(800)]),
        ])
        let scene = document("Scene.padded", .scene, [
            "name": .string("Padded"), "width": .integer(4_000), "height": .integer(3_000),
            "grid": .object(["size": .integer(100)]),
        ], embedded: [token, wall])

        // No "padding" in the data is Foundry's default of a quarter, rounded up to whole cells: 1000 and 800.
        let map = try #require(try await mapped(scene, as: .scene, category: .scenes).compactMap { $0 as? MapModel }.first)

        #expect(map.mapPins.map(\.location) == [CGPoint(x: 50, y: 50)])
        #expect(map.walls.map(\.start) == [.zero])
        #expect(map.walls.map(\.end) == [CGPoint(x: 100, y: 0)])
    }

    @Test("The offset of the background moves the picture on the canvas")
    func backgroundOffset() throws {
        let geometry = try #require(FoundryProjectionGeometry.sceneGeometry(in: .object([
            "width": .integer(1_000), "height": .integer(1_000), "padding": .integer(0),
            "grid": .object(["size": .integer(100)]),
            "background": .object(["offsetX": .integer(30), "offsetY": .integer(-20)]),
        ])))

        #expect(geometry.origin == CGPoint(x: -30, y: 20))
    }

    /// CODE_AUDIT_32 §5.83
    @Test("The grid of an old scene and the length of its squares are read")
    func gridSizeAndLength() throws {
        func geometry(_ data: [String: FoundryJSONValue]) throws -> FoundrySceneProjectionGeometry {
            try #require(FoundryProjectionGeometry.sceneGeometry(in: .object(data)))
        }
        let old = try geometry(["grid": .integer(70), "gridDistance": .integer(5), "gridUnits": .string("ft.")])
        #expect(old.gridSize == 70)
        #expect(abs(old.pixelsPerMeter - 70 / 1.524) < 0.001)

        let metric = try geometry(["grid": .object(["size": .integer(100), "distance": .number(1.5), "units": .string("m")])])
        #expect(abs(metric.pixelsPerMeter - 100 / 1.5) < 0.001)

        let unknown = try geometry(["grid": .object(["size": .integer(100), "distance": .integer(1), "units": .string("sq")])])
        #expect(unknown.pixelsPerMeter == 0)
    }

    @Test("What an Adventure document holds is imported also with Adventures switched off")
    func adventureSwitchedOff() async throws {
        let table = document("Adventure.a.RollTable.b", .rollTable, ["name": .string("Loot")])
        let adventure = document("Adventure.a", .adventure, ["name": .string("Lost Mine")], embedded: [table])

        let models = try await mapped(adventure, as: .adventure, category: .tables)

        #expect(models.compactMap { $0 as? TableModel }.map(\.name) == ["Loot"])
        #expect(models.count == 1)
    }

    @Test("Table results without a name stand in the order of their ranges and show no id")
    func unnamedResults() async throws {
        func result(_ id: String, _ from: Int64, _ text: String) -> FoundryDocument {
            document("table.Result.\(id)", .tableResult, [
                "range": .array([.integer(from), .integer(from)]), "text": .string(text), "type": .integer(0),
            ])
        }
        let table = document("RollTable.a", .rollTable, ["name": .string("Loot")], embedded: [
            result("zz", 2, "A rope"), result("aa", 3, "A lamp"), result("mm", 1, "Nothing"),
        ])

        let model = try #require(try await mapped(table, as: .rollTable, category: .tables).compactMap { $0 as? TableModel }.first)

        #expect(model.entries.map(\.name) == ["", "", ""])
        #expect(model.entries.map { $0.content.split(separator: "\n").first.map(String.init) } == ["Nothing", "A rope", "A lamp"])
    }

    private func mapped(
        _ document: FoundryDocument, as type: FoundryDocumentType, category: FoundryImportCategory
    ) async throws -> [Any] {
        let package = FoundryVTTImportPackage(
            kind: .world,
            manifestPath: nil,
            manifest: nil,
            collections: [FoundryDocumentCollection(
                id: "documents", name: "documents", label: "Documents", sourcePath: "data/documents",
                declaredDocumentType: type, documents: [document], folders: []
            )],
            resources: [],
            diagnostics: [],
            statistics: FoundryVTTImportStatistics(
                collectionCount: 1, topLevelDocumentCount: 1, embeddedDocumentCount: document.embeddedDocuments.count,
                folderCount: 0, unknownFieldCount: 0, documentCounts: [type.rawValue: 1]
            )
        )
        let result = try await FoundryVTTDomainMapper().map(
            package: package,
            sourceUrl: URL(filePath: "/tmp/foundry-audit-32.json"),
            sourceScopeId: UUID(),
            selectedCategories: [category],
            resourceLoader: { _ in Data() }
        )
        return result.batch.items.map { $0.model as Any }
    }

    private func document(
        _ id: String, _ type: FoundryDocumentType, _ data: [String: FoundryJSONValue], embedded: [FoundryDocument] = []
    ) -> FoundryDocument {
        FoundryDocument(
            id: id,
            documentId: id,
            documentType: type,
            subtype: nil,
            name: data["name"]?.stringValue ?? "",
            folderId: nil,
            sort: nil,
            imagePath: nil,
            descriptionHTML: nil,
            parentId: nil,
            embeddedDocuments: embedded,
            references: [],
            unknownFieldNames: [],
            rawData: .object(data)
        )
    }
}
