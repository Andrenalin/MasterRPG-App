// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG
import PhotoRPG

extension AdventureRootModel {
    /// The real modules behind "New Adventure from PDF": the PDF module's text and this module's save.
    @MainActor
    var pdfImportSteps: AdventurePdfImportSteps {
        AdventurePdfImportSteps(
            read: { [pdfRoot] pdfId, progress in
                try await pdfRoot.adventureContent(for: pdfId, progress: progress)
            },
            save: { [weak self] content, progress in
                guard let self else { return UUID() }
                return await saveImportedAdventure(content, progress: progress)
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" }
        )
    }

    /// Saves the Adventure a PDF was read into, in the library also during a game (like
    /// `CreateAdventureIntent`). Each section is an entry: its title is the entry's name, its text
    /// the content. Every picture of the PDF becomes a Photo; the entry whose section holds a
    /// picture of the story ends with a line of links to those photos. The pictures of creatures and
    /// maps are Photos, too, for the Characters and Maps made from them, but the Adventure does not
    /// link them. Nothing is saved before this call, so a cancelled import leaves nothing behind.
    /// - Returns: the new Adventure's id.
    @MainActor
    func saveImportedAdventure(_ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil) async -> UUID {
        var links: [Int: [String]] = [:]
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.pictures.count))
        for (done, picture) in content.pictures.enumerated() {
            // A picture whose file cannot be written is left out; the rest of the import goes on.
            if let photoId = await photoRoot.addPhoto(data: picture.data, name: picture.name),
               picture.use == .adventure, let sectionIndex = picture.sectionIndex {
                links[sectionIndex, default: []].append(LinkBuilder.markdown(name: picture.name, module: .photo, itemId: photoId))
            }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.pictures.count))
        }
        let entries = content.text.sections.enumerated().map { index, section in
            AdventureEntryModel(
                id: UUID(),
                name: Self.entryName(of: section),
                content: Self.entryContent(of: section, links: links[index] ?? [])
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

    /// The section's text with a line of links to its pictures at the end.
    static func entryContent(of section: AdventureTextSection, links: [String]) -> String {
        guard !links.isEmpty else { return section.content }
        let line = links.joined(separator: " · ")
        return section.content.isEmpty ? line : section.content + "\n\n" + line
    }

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) is named after its page.
    private static func entryName(of section: AdventureTextSection) -> String {
        let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
