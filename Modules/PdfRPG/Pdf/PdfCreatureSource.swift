// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// What the PDF module hands over for "New Monsters & NPCs from PDF": the name of the PDF and the creatures and persons
/// whose stat blocks were found in it, each with its portrait when the PDF has a picture of it. "New Adventure from PDF"
/// hands the stat blocks of its text over in the same shape.
public struct PdfCreatureContent: Sendable {
    public init(name: String, creatures: [AdventureCharacter], portraits: [Int: AdventurePicture] = [:], portraitIndices: [Int: Int] = [:]) {
        self.name = name
        self.creatures = creatures
        self.portraits = portraits
        self.portraitIndices = portraitIndices
    }

    /// The creatures of the stat blocks the text reader labelled as `character` in `text`; the portrait of each is the
    /// picture of `pictures` that the picture phase put with its stat block (`AdventurePictureUse.character(segment:)`).
    public init(name: String, text: AdventureText, classification: AdventureClassification, pictures: [AdventurePicture]) {
        let creatures = AdventureStatBlockReader.characters(in: text, classification: classification)
        var portraits: [Int: AdventurePicture] = [:]
        var portraitIndices: [Int: Int] = [:]
        for creature in creatures {
            guard let index = pictures.firstIndex(where: { $0.use == .character(segment: creature.segmentIndex) }) else { continue }
            portraits[creature.segmentIndex] = pictures[index]
            portraitIndices[creature.segmentIndex] = index
        }
        self.init(name: name, creatures: creatures, portraits: portraits, portraitIndices: portraitIndices)
    }

    public let name: String
    /// The creatures in the order of the text.
    public var creatures: [AdventureCharacter]
    /// The portrait of a creature, by its `AdventureCharacter.segmentIndex`.
    public let portraits: [Int: AdventurePicture]
    /// The index of a creature's portrait in the pictures it was chosen from, by its `segmentIndex`: an Adventure saves
    /// no Photo of its own for it.
    public let portraitIndices: [Int: Int]
    /// The language the PDF is written in: the item's name, description and tags are generated in it.
    public var language = OutputLanguage.forCurrentLocale()
    /// An equal Character or portrait of the library is used instead of making a new one (see `PdfImportSettings`).
    public var reusesExisting = false

    /// Nothing was found.
    public var isEmpty: Bool { creatures.isEmpty }
    public var count: Int { creatures.count }
}

public extension PdfRootModel {
    /// The creatures and persons of the PDF item `itemId`: the text is read and its sections labelled like "New Adventure
    /// from PDF" does (a run of labels and values is a stat block), and the pictures that belong to a stat block are
    /// extracted as portraits. Downloads the file when it is only an iCloud placeholder. Both are read off the main actor;
    /// `progress` tells where the reading is, page by page.
    func creatureContent(for itemId: UUID, progress: AdventurePdfProgressHandler? = nil) async throws -> PdfCreatureContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let language = await documentLanguage(for: itemId)
        let text = try await AdventurePdfText.read(document, progress: progress)
        let classification = await PdfAdventureAssembly.classification(of: text)
        guard classification.segments.contains(where: { $0.kind == .character }) else {
            return PdfCreatureContent(name: name, creatures: [])
        }
        // The pixels of the portraits only: the other pictures are not wanted here.
        let found = try await AdventurePdfPictures.read(
            document, text: text, classification: classification,
            including: { if case .character = $0 { true } else { false } },
            progress: progress
        )
        // A picture the model sees as a map is no portrait.
        let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification, progress: progress)
        let named = await PdfAdventureAssembly.named(pictures, pdfName: name)
        var content = await PdfAdventureAssembly.creatures(name: name, text: text, classification: classification, pictures: named)
        content.language = language
        return content
    }
}

#endif
