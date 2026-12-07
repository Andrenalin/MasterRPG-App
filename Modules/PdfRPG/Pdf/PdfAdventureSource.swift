// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Adventure from PDF": the name of the PDF and its text
/// as titles and content, with the report on how far the text can be trusted, and its pictures.
public struct PdfAdventureContent: Sendable {
    public init(name: String, text: AdventureText, pictures: [AdventurePicture] = []) {
        self.name = name
        self.text = text
        self.pictures = pictures
    }

    public let name: String
    public let text: AdventureText
    /// The pictures of the PDF, named after the PDF, in reading order. Each says which section it
    /// sits in and whether it belongs to the story, to a creature or to a map.
    public let pictures: [AdventurePicture]
}

public extension PdfRootModel {
    /// The text and the pictures of the PDF item `itemId`. Downloads the file when it is only an
    /// iCloud placeholder. Both are read off the main actor; `progress` tells where the reading is,
    /// page by page.
    func adventureContent(for itemId: UUID, progress: AdventurePdfProgressHandler? = nil) async throws -> PdfAdventureContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let text = try await AdventurePdfText.read(document, progress: progress)
        let pictures = try await AdventurePdfPictures.read(document, text: text, classification: text.classified(), progress: progress)
        return PdfAdventureContent(name: name, text: text, pictures: AdventurePdfPictures.named(pictures, pdfName: name))
    }
}

#endif
