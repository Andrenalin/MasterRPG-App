// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Adventure from PDF": the name of the PDF and its text
/// as titles and content, with the report on how far the text can be trusted.
public struct PdfAdventureContent: Sendable {
    public init(name: String, text: AdventureText) {
        self.name = name
        self.text = text
    }

    public let name: String
    public let text: AdventureText
}

public extension PdfRootModel {
    /// The text of the PDF item `itemId`. Downloads the file when it is only an iCloud
    /// placeholder. The text is read off the main actor.
    func adventureContent(for itemId: UUID) async throws -> PdfAdventureContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let text = try await AdventurePdfText.read(document)
        return PdfAdventureContent(name: name, text: text)
    }
}

#endif
