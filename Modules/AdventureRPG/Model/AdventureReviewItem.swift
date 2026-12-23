// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG

/// What "New Adventure from PDF" made that the user can check afterwards: one Photo, Map, Character or Table, or one entry
/// of the Adventure that holds text.
struct AdventureReviewItem: Identifiable, Sendable, Equatable {
    /// The kinds in the order of the review: Photos, Tables, Characters, Maps, then the entries of the Adventure.
    enum Kind: Int, CaseIterable, Sendable {
        case photo, table, character, map, entry
    }

    let id: UUID
    var kind: Kind
    /// The id of the Photo, Map, Character or Table; `nil` for an entry of the Adventure.
    var itemId: UUID?
    /// The id of the entry of the Adventure, for `Kind.entry`.
    var entryId: UUID?
    var name: String
    /// Where it was found. Empty when only the page is known.
    var areas: [PdfPageArea]
    /// The first page of the item, 1-based.
    var page: Int
    /// The link to the item in the entries of the Adventure; `nil` when the Adventure does not link it.
    var link: String?
    /// The text of the PDF that went into the item and is gone from the Adventure: given back when the item is deleted.
    var sourceText: String
    /// The Photo that belongs to the item (the background of a Map, the portrait of a Character): it goes with it.
    var photoId: UUID?
    /// The places of the entries of the item that have one of their own, by the id of the entry (the rooms of a Map). An entry
    /// of the Adventure has its place in the `areas` of its own review item; the entries of a Character or Table have none.
    var entryAreas: [UUID: [PdfPageArea]]

    init(
        kind: Kind, itemId: UUID? = nil, entryId: UUID? = nil, name: String, page: Int, areas: [PdfPageArea] = [], link: String? = nil,
        sourceText: String = "", photoId: UUID? = nil, entryAreas: [UUID: [PdfPageArea]] = [:]
    ) {
        self.entryAreas = entryAreas
        self.id = UUID()
        self.kind = kind
        self.itemId = itemId
        self.entryId = entryId
        self.photoId = photoId
        self.name = name
        self.page = page
        self.areas = areas
        self.link = link
        self.sourceText = sourceText
    }
}

/// A link of an Adventure the library had whose item was gone, pointed by an import at the item that stands for it now.
/// Discard, or removing that item in the review, puts the link back as it was.
struct AdventureRepointedLink: Sendable, Equatable {
    var entryId: UUID
    var oldLink: String
    var newLink: String
    /// The item `newLink` points to.
    var newItemId: UUID
}

/// What the save of an import hands back: the Adventure and what is to be reviewed.
struct AdventurePdfImportResult: Sendable, Equatable {
    var adventureId: UUID
    var items: [AdventureReviewItem] = []
    /// What the import took from the library instead of making it.
    var reuse = ImportReuse()
    /// The links of a library Adventure the import pointed anew.
    var repointedLinks: [AdventureRepointedLink] = []
}

/// What the review needs of a finished import: the Adventure, the PDF it was read from and the items to check.
struct AdventurePdfReviewSession: Sendable, Equatable {
    var adventureId: UUID
    var pdfId: UUID
    var name: String
    var items: [AdventureReviewItem]
    /// The language the items are described in; `nil` when the review may detect it.
    var language: OutputLanguage?
    /// The reference Character the stat blocks were read into; `nil` when the user chose none.
    var templateId: UUID?
    /// What the import took from the library: the review never deletes it.
    var reuse = ImportReuse()
    /// The links of a library Adventure the import pointed anew.
    var repointedLinks: [AdventureRepointedLink] = []
}

#endif
