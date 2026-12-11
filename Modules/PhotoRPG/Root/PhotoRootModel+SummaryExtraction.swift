// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

extension PhotoRootModel {
    /// The extractor of this module: a Photo is analyzed from its picture (Apple Intelligence on OS 27; a photo the on-device
    /// model cannot take goes to Private Cloud Compute only when the person allowed that).
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        let controller = itemController
        return ImportedSummaryExtractor(
            module: .photo,
            itemController: controller,
            editController: editController,
            loadImage: { await controller.analysisImage(for: $0) }
        )
    }

    /// The Photos an import made, to be described in the language of the PDF. `page` is the page the picture is on.
    @MainActor
    public func summaryGroup(of photos: [(id: UUID, page: Int?)]) -> ImportedSummaryExtractor.Group {
        var seen = Set<UUID>()
        let unique = photos.filter { seen.insert($0.id).inserted }
        return ImportedSummaryExtractor.Group(
            extractor: summaryExtractor,
            items: unique.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
        )
    }
}

#endif
