// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG

extension AdventureRootModel {
    /// The real modules behind "New Adventure from PDF": the PDF module's text and this module's save.
    @MainActor
    var pdfImportSteps: AdventurePdfImportSteps {
        AdventurePdfImportSteps(
            read: { [pdfRoot] pdfId in
                try await pdfRoot.adventureContent(for: pdfId)
            },
            save: { [weak self] content in
                guard let self else { return UUID() }
                return saveImportedAdventure(content)
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" }
        )
    }

    /// Saves the Adventure a PDF was read into, in the library also during a game (like
    /// `CreateAdventureIntent`). Each section is an entry: its title is the entry's name, its text
    /// the content. Nothing is saved before this call, so a cancelled import leaves nothing behind.
    /// - Returns: the new Adventure's id.
    @MainActor
    func saveImportedAdventure(_ content: PdfAdventureContent) -> UUID {
        let entries = content.text.sections.map { section in
            AdventureEntryModel(
                id: UUID(),
                name: Self.entryName(of: section),
                content: section.content
            )
        }
        let model = AdventureModel(
            id: UUID(),
            name: content.name.trimmingCharacters(in: .whitespacesAndNewlines),
            entries: entries
        )
        itemController.replace(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) is named after its page.
    private static func entryName(of section: AdventureTextSection) -> String {
        let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
