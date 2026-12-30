// @copyright André Trettin

import CoreRPG
import CoreGraphics
import Foundation
import MapRPG
import PhotoRPG
import UniformTypeIdentifiers

@MainActor
struct UniversalVTTDomainMapper {
    func map(
        document: UniversalVTTDocument,
        sourceUrl: URL,
        sourceScopeId: UUID,
        resourceLoader: @escaping FoundryResourceLoader
    ) async throws -> FoundryMappedImport {
        try Task.checkCancellation()
        await Task.yield()
        try Task.checkCancellation()
        let sourceName = FoundryTextDecoder.plainText(
            fromHTML: sourceUrl.deletingPathExtension().lastPathComponent
        )
        let sourceIdentifier = "universal-vtt#\(sourceScopeId.uuidString.lowercased())"
        let photoId = FoundryRuleIdentity.uuid(for: "\(sourceIdentifier)#photo")
        let mapId = FoundryRuleIdentity.uuid(for: "\(sourceIdentifier)#map")
        let provenance = ExternalImportProvenance(
            source: "Universal VTT",
            sourceScopeId: sourceScopeId,
            packageIdentifier: sourceIdentifier,
            sourcePath: sourceUrl.lastPathComponent,
            sourceVersion: document.formatVersion.map { String($0) }
        )
        let imageExtension = URL(filePath: document.imageResource.logicalPath).pathExtension
        // A file name is not a URL: `Crypt #2.dd2vtt` keeps its `#`, so the plan must not cut
        // the name at the first `#`/`?`. See CODE_AUDIT §5.14.
        guard let normalizationPlan = FoundryMediaNormalizer.plan(
            forPackagedPath: "\(sourceName).\(imageExtension)"
        ), normalizationPlan.kind == .image else {
            throw FoundryMediaNormalizationError.invalidImage
        }

        let attachment = ExternalImportAttachment(
            id: photoId,
            fileId: photoId,
            suggestedFilename: normalizationPlan.suggestedFilename,
            contentTypeIdentifier: normalizationPlan.contentTypeIdentifier,
            expectedByteCount: nil,
            contentHash: nil,
            load: {
                let sourceData = try await resourceLoader(document.imageResource)
                return try await normalizationPlan.normalize(sourceData)
            }
        )
        let photo = PhotoModel.empty(photoId)
        photo.name = sourceName
        photo.description = "Map image embedded in \(sourceUrl.lastPathComponent)."
        photo.category = .photo
        photo.tags = ["Universal VTT"]

        let pixelsPerGrid = document.resolution.pixelsPerGrid
        let width = max(1, document.resolution.mapSize.x * pixelsPerGrid)
        let height = max(1, document.resolution.mapSize.y * pixelsPerGrid)
        let walls = walls(from: document, sourceIdentifier: sourceIdentifier)
        try Task.checkCancellation()
        let lightDescription = document.lights.isEmpty
            ? ""
            : "\n\n\(document.lights.count) light definitions are retained in the normalized source archive."
        let map = MapModel(
            id: mapId,
            name: sourceName,
            description: "Imported Universal VTT map.\(lightDescription)",
            tags: [String(localized: "Universal VTT", bundle: .module)],
            category: .dungeon,
            photoId: photoId,
            width: width,
            height: height,
            walls: walls,
            hexMapScale: pixelsPerGrid,
            // A square of the grid is 5 feet, as the format's maps are drawn: light and sight reach as far as they should.
            pixelsPerMeter: pixelsPerGrid / 1.524
        )

        let photoItem = ExternalImportBatchItem(
            id: photoId,
            module: .photo,
            name: photo.name,
            model: photo,
            provenance: provenance,
            attachment: attachment
        )
        let mapItem = ExternalImportBatchItem(
            id: mapId,
            module: .map,
            name: map.name,
            model: map,
            provenance: provenance,
            warnings: document.lights.isEmpty
                ? []
                : [String(localized: "Universal VTT lights have no MapRPG runtime equivalent and remain in the raw archive.", bundle: .module)]
        )
        let warnings = document.lights.isEmpty
            ? []
            : [String(localized: "Universal VTT light definitions are preserved for a future spatial-light model.", bundle: .module)]
        let batch = ExternalImportBatch(
            id: FoundryRuleIdentity.uuid(for: "\(sourceIdentifier)#batch"),
            title: sourceName,
            provenance: provenance,
            items: [photoItem, mapItem],
            warnings: warnings
        )
        let package = syntheticPackage(
            document: document,
            sourceName: sourceName,
            sourceIdentifier: sourceIdentifier
        )
        let mappings = [
            FoundryImportMapping(
                foundryIdentifier: "\(sourceIdentifier)#image",
                references: [FoundryImportMappingReference(module: .photo, itemId: photoId)]
            ),
            FoundryImportMapping(
                foundryIdentifier: "\(sourceIdentifier)#scene",
                references: [FoundryImportMappingReference(module: .map, itemId: mapId)]
            )
        ]
        return FoundryMappedImport(
            batch: batch,
            mappings: mappings,
            archiveId: sourceScopeId,
            rawOnlyDocumentCount: document.lights.count,
            missingResources: [],
            unsupportedResources: [],
            archivePackage: package
        )
    }
}

private extension UniversalVTTDomainMapper {
    func walls(from document: UniversalVTTDocument, sourceIdentifier: String) -> [MapWallModel] {
        var result: [MapWallModel] = []
        appendSegments(
            document.lineOfSight,
            kind: "line-of-sight",
            sourceIdentifier: sourceIdentifier,
            resolution: document.resolution,
            to: &result
        )
        appendSegments(
            document.objectsLineOfSight,
            kind: "object-line-of-sight",
            sourceIdentifier: sourceIdentifier,
            resolution: document.resolution,
            to: &result
        )
        for (index, portal) in document.portals.enumerated() {
            let endpoints: (UniversalVTTPoint, UniversalVTTPoint)?
            if portal.bounds.count >= 2, let first = portal.bounds.first, let last = portal.bounds.last {
                endpoints = (first, last)
            } else if let position = portal.position {
                // Universal VTT portal rotation is already expressed in radians.
                let radians = portal.rotation ?? 0
                let halfLength = 0.5
                let dx = cos(radians) * halfLength
                let dy = sin(radians) * halfLength
                endpoints = (
                    UniversalVTTPoint(x: position.x - dx, y: position.y - dy),
                    UniversalVTTPoint(x: position.x + dx, y: position.y + dy)
                )
            } else {
                endpoints = nil
            }
            guard let endpoints else { continue }
            let key = "\(sourceIdentifier)#portal#\(index)"
            result.append(MapWallModel(
                id: FoundryRuleIdentity.uuid(for: key),
                sourceIdentifier: key,
                start: point(endpoints.0, resolution: document.resolution),
                end: point(endpoints.1, resolution: document.resolution),
                movementRestriction: .normal,
                sightRestriction: .normal,
                doorType: .door,
                doorState: portal.isClosed ? .closed : .open,
                rawMetadata: portal.rawData
            ))
        }
        return result
    }

    func appendSegments(
        _ paths: [[UniversalVTTPoint]],
        kind: String,
        sourceIdentifier: String,
        resolution: UniversalVTTResolution,
        to result: inout [MapWallModel]
    ) {
        for (pathIndex, path) in paths.enumerated() where path.count > 1 {
            for segmentIndex in 0..<(path.count - 1) {
                let key = "\(sourceIdentifier)#\(kind)#\(pathIndex)#\(segmentIndex)"
                result.append(MapWallModel(
                    id: FoundryRuleIdentity.uuid(for: key),
                    sourceIdentifier: key,
                    start: point(path[segmentIndex], resolution: resolution),
                    end: point(path[segmentIndex + 1], resolution: resolution),
                    movementRestriction: .normal,
                    sightRestriction: .normal
                ))
            }
        }
    }

    func point(_ point: UniversalVTTPoint, resolution: UniversalVTTResolution) -> CGPoint {
        CGPoint(
            x: (point.x - resolution.mapOrigin.x) * resolution.pixelsPerGrid,
            y: (point.y - resolution.mapOrigin.y) * resolution.pixelsPerGrid
        )
    }

    func syntheticPackage(
        document: UniversalVTTDocument,
        sourceName: String,
        sourceIdentifier: String
    ) -> FoundryVTTImportPackage {
        let scene = FoundryDocument(
            id: "\(sourceIdentifier)#scene",
            documentId: sourceIdentifier,
            documentType: .scene,
            subtype: "UniversalVTT",
            name: sourceName,
            folderId: nil,
            sort: nil,
            imagePath: document.imageResource.logicalPath,
            descriptionHTML: nil,
            parentId: nil,
            embeddedDocuments: [],
            references: [],
            unknownFieldNames: document.rawData.objectValue?.keys.sorted() ?? [],
            rawData: document.rawData
        )
        let collection = FoundryDocumentCollection(
            id: "\(sourceIdentifier)#collection",
            name: sourceName,
            label: "Universal VTT",
            sourcePath: sourceName,
            declaredDocumentType: .scene,
            documents: [scene],
            folders: []
        )
        return FoundryVTTImportPackage(
            sourceSHA256: document.sourceSHA256,
            kind: .exportedDocument,
            manifestPath: nil,
            manifest: nil,
            collections: [collection],
            resources: [document.imageResource],
            diagnostics: [],
            statistics: FoundryVTTImportStatistics(
                collectionCount: 1,
                topLevelDocumentCount: 1,
                embeddedDocumentCount: 0,
                folderCount: 0,
                unknownFieldCount: document.rawData.objectValue?.count ?? 0,
                documentCounts: [FoundryDocumentType.scene.rawValue: 1]
            )
        )
    }

}
