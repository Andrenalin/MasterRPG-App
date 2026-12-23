// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// What the PDF module hands over for "New Map from PDF": the name of the PDF and the maps found in it, each a picture
/// with the rooms of its key. "New Adventure from PDF" hands the maps of its text and pictures over in the same shape.
public struct PdfMapContent: Sendable {
    public init(name: String, maps: [AdventureMap]) {
        self.name = name
        self.maps = maps
    }

    public let name: String
    public let maps: [AdventureMap]
    /// The language the PDF is written in: the item's name, description and tags are generated in it.
    public var language = OutputLanguage.forCurrentLocale()
    /// An equal Map of the library is used instead of making a new one (see `PdfImportSettings`).
    public var reusesExisting = false

    /// Nothing was found.
    public var isEmpty: Bool { maps.isEmpty }
    public var count: Int { maps.count }
}

public extension PdfRootModel {
    /// The maps of the PDF item `itemId`: the text is read and its sections labelled like "New Adventure from PDF" does
    /// (a level title and its numbered rooms are a map), and the pictures that belong to such a level are extracted. Downloads
    /// the file when it is only an iCloud placeholder. Both are read off the main actor; `progress` tells where the reading
    /// is, page by page.
    func mapContent(for itemId: UUID, progress: AdventurePdfProgressHandler? = nil) async throws -> PdfMapContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let language = await documentLanguage(for: itemId)
        let text = try await AdventurePdfText.read(document, progress: progress)
        let classification = await PdfAdventureAssembly.classification(of: text)
        // A level name on a picture (a floor plan labelled "Erdgeschoss") and the model finish what the key of the rooms
        // does not: without a group of the text, a labelled or classified picture is still a map.
        let classifies = PdfPictureClassifier.isAvailable
        guard !classification.maps.isEmpty || classifies || !text.labels.isEmpty else { return PdfMapContent(name: name, maps: []) }
        // The pixels of the pictures of the maps only, unless the model looks at the others for maps.
        let found: [AdventurePicture]
        if classifies {
            found = try await AdventurePdfPictures.read(document, text: text, classification: classification, progress: progress)
        } else {
            found = try await AdventurePdfPictures.read(
                document, text: text, classification: classification,
                including: { if case .map = $0 { true } else { false } },
                progress: progress
            )
        }
        let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification, progress: progress)
        let named = await PdfAdventureAssembly.named(pictures, pdfName: name)
        var content = await PdfAdventureAssembly.maps(name: name, text: text, classification: classification, pictures: named)
        content.language = language
        return content
    }
}

#endif
