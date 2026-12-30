// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG

// MARK: - A Photo for a Character or a Map

extension AdventurePdfReviewController {
    /// Who gets the Photo: a Character or Map the import made (the id of its `AdventureReviewItem`), or a new one.
    enum PhotoOwner: Hashable, Sendable {
        case existing(UUID)
        case new
    }

    /// The Characters or Maps of `items` that have no Photo, the ones a Photo the import did not recognise can be given to.
    static func owners(for target: Retype, in items: [AdventureReviewItem]) -> [AdventureReviewItem] {
        let kind: AdventureReviewItem.Kind
        switch target {
        case .character: kind = .character
        case .map: kind = .map
        case .photo, .table, .text: return []
        }
        return items.filter { $0.kind == kind && $0.photoId == nil && $0.itemId != nil }
    }

    /// A text box is next to a Photo when it is on its page and at most this far (points) from it.
    static let maximumBoxGap: CGFloat = 60

    /// The entries of the Adventure whose text box is next to the Photo, the nearest first.
    static func entriesNext(to photo: AdventureReviewItem, in items: [AdventureReviewItem]) -> [AdventureReviewItem] {
        let places = photo.areas.filter { $0.page == photo.page }.map(\.rect)
        guard !places.isEmpty else { return [] }
        let found: [(item: AdventureReviewItem, gap: CGFloat)] = items.compactMap { item in
            guard item.kind == .entry else { return nil }
            let gaps = item.areas.filter { $0.page == photo.page }.flatMap { area in places.map { gap(from: area.rect, to: $0) } }
            guard let nearest = gaps.min(), nearest <= maximumBoxGap else { return nil }
            return (item, nearest)
        }
        return found.sorted { $0.gap < $1.gap }.map(\.item)
    }

    /// The text of the Adventure a Map made from `photo` can take as its rooms: the entries next to the Photo, then the others in
    /// the order of the text.
    static func roomTexts(for photo: AdventureReviewItem, in items: [AdventureReviewItem]) -> (next: [AdventureReviewItem], others: [AdventureReviewItem]) {
        let next = entriesNext(to: photo, in: items).filter { $0.entryId != nil }
        let nextIds = Set(next.map(\.id))
        let others = items.filter { $0.kind == .entry && $0.entryId != nil && !nextIds.contains($0.id) }
        return (next, others)
    }

    /// The distance between two rectangles; 0 when they touch or overlap.
    static func gap(from first: CGRect, to second: CGRect) -> CGFloat {
        let horizontal = max(0, max(first.minX - second.maxX, second.minX - first.maxX))
        let vertical = max(0, max(first.minY - second.maxY, second.minY - first.maxY))
        return (horizontal * horizontal + vertical * vertical).squareRoot()
    }

    /// Gives the Photo `photo` to a Character or Map. An existing one gets the Photo as its portrait or background; a new one
    /// is made from the Photo and the text boxes next to it (a stat block that was no Character is read as one), the Photo
    /// being its portrait or background, and takes the place of the Photo in the review. Both are described like the import
    /// describes what it made ("Extract Information"), and the Photo's link in the Adventure goes to the Character or Map.
    /// - Parameters:
    ///   - items: the items of the review, for the existing owners and the text boxes next to the Photo.
    ///   - describesOwner: `false` for an existing owner whose description the user has changed: it is kept.
    func assign(
        _ photo: AdventureReviewItem, as target: Retype, to owner: PhotoOwner, items: [AdventureReviewItem], adventureId: UUID,
        pdfName: String, language: OutputLanguage?, templateId: UUID?, describesOwner: Bool = true
    ) async -> RetypeOutcome {
        guard photo.kind == .photo, let photoId = photo.itemId else { return .failed(Self.missing) }
        let kind: AdventureReviewItem.Kind
        switch target {
        case .character: kind = .character
        case .map: kind = .map
        case .photo, .table, .text: return .failed(Self.missing)
        }
        let result: AdventureReviewItem
        switch owner {
        case .existing(let reviewId):
            // What the library had is not changed by a review, so it cannot get the Photo.
            guard var existing = items.first(where: { $0.id == reviewId }), existing.kind == kind, existing.photoId == nil,
                  let ownerId = existing.itemId, !reuse.keeps(ownerId) else { return .failed(Self.missing) }
            if kind == .character {
                root.characterRoot.setPortrait(photoId, ofCharacter: ownerId)
            } else {
                await root.mapRoot.setBackground(photoId, ofMap: ownerId)
            }
            // The Photo is no picture of the Adventure any more.
            takeOut(photo, adventureId: adventureId, restoring: "")
            existing.photoId = photoId
            existing.areas += photo.areas
            result = existing
        case .new:
            let made = kind == .character
                ? await newCharacter(from: photo, photoId: photoId, items: items, adventureId: adventureId, templateId: templateId, pdfName: pdfName)
                : await newMap(from: photo, photoId: photoId, items: items, adventureId: adventureId, pdfName: pdfName)
            guard let made else { return .failed(Self.missing) }
            result = made
        }
        guard let ownerId = result.itemId else { return .failed(Self.missing) }
        if owner == .new || describesOwner {
            await describe(kind, id: ownerId, page: result.page, pdfName: pdfName, language: language)
        }
        return owner == .new ? .replaced([result]) : .assigned(result)
    }

    /// "Extract Information" on the Character or Map, in the language of the PDF.
    func describe(_ kind: AdventureReviewItem.Kind, id: UUID, page: Int, pdfName: String, language: OutputLanguage?) async {
        // What the library had keeps its description and tags.
        guard !reuse.keeps(id) else { return }
        let extractor = kind == .character ? root.characterRoot.summaryExtractor : root.mapRoot.summaryExtractor
        await ImportedSummaryExtractor.run(
            [ImportedSummaryExtractor.Group(extractor: extractor, items: [ImportedSummaryExtractor.Item(id: id, page: page)])],
            pdfName: pdfName, language: language ?? .forCurrentLocale()
        )
    }

    /// The most words beside its values a stat block may have to count as one and nothing more.
    static let mostWordsBesideValues = 30

    /// Whether the text a creature was read from tells more than its values.
    static func holdsMoreThanStatBlock(_ creature: AdventureCharacter) -> Bool {
        creature.description.split(whereSeparator: \.isWhitespace).count > mostWordsBesideValues
    }

    /// A Character with the Photo as its portrait. The text box next to the Photo that is a stat block gives the values (and
    /// is the Character's entry of the Adventure from then on, like for an entry made a Character); without one it is a
    /// Character with a name and the portrait only.
    private func newCharacter(
        from photo: AdventureReviewItem, photoId: UUID, items: [AdventureReviewItem], adventureId: UUID, templateId: UUID?, pdfName: String
    ) async -> AdventureReviewItem? {
        var creature: AdventureCharacter?
        var box: AdventureReviewItem?
        var boxText = ""
        /// Whether the box holds more than a stat block, so that its text stays in the Adventure.
        var keepsText = false
        for candidate in Self.entriesNext(to: photo, in: items) {
            guard let entry = entry(of: candidate, adventureId: adventureId),
                  let read = AdventureStatBlockReader.character(from: entry.content, name: entry.name, page: candidate.page) else { continue }
            creature = read
            box = candidate
            boxText = entry.content
            keepsText = Self.holdsMoreThanStatBlock(read)
            break
        }
        let name = creature?.name ?? photo.name
        let blank = AdventureCharacter(
            segmentIndex: 0, name: name, sectionIndex: 0, page: photo.page, result: CharacterImportResult(sections: [], pendingDice: []),
            description: ""
        )
        let content = PdfCreatureContent(name: name, creatures: [creature ?? blank])
        let saved = await root.characterRoot.importPdfCreatures(content, templateId: templateId)
        guard let imported = saved[(creature ?? blank).segmentIndex] else { return nil }
        await file(imported.id, as: .character, among: items, pdfName: pdfName)
        root.characterRoot.setPortrait(photoId, ofCharacter: imported.id)
        let link = LinkBuilder.markdown(name: imported.name, module: .value, itemId: imported.id)
        if let box, let entryId = box.entryId {
            // The Photo's link leaves the Adventure; the text box that became the Character holds the link instead of its
            // text, or behind it where the box tells more than the stat block: the story would be lost. See CODE_AUDIT_32 §5.49.
            takeOut(photo, adventureId: adventureId, restoring: "")
            setContent(of: entryId, to: keepsText ? "\(boxText)\n\n\(link)" : link, adventureId: adventureId)
        } else if let old = photo.link {
            replaceLink(old, with: link, adventureId: adventureId)
        }
        return AdventureReviewItem(
            kind: .character, itemId: imported.id, name: imported.name, page: photo.page, areas: photo.areas + (box?.areas ?? []),
            // Text that stayed in the Adventure is not given back when the Character is deleted.
            link: link, sourceText: keepsText ? "" : boxText, photoId: photoId
        )
    }

    /// A Map with the Photo as its background.
    private func newMap(
        from photo: AdventureReviewItem, photoId: UUID, items: [AdventureReviewItem], adventureId: UUID, pdfName: String
    ) async -> AdventureReviewItem? {
        let mapId = await root.mapRoot.addMap(named: photo.name, photoId: photoId)
        await file(mapId, as: .map, among: items, pdfName: pdfName)
        let link = LinkBuilder.markdown(name: photo.name, module: .map, itemId: mapId)
        if let old = photo.link {
            replaceLink(old, with: link, adventureId: adventureId)
        } else {
            addLinkEntry(link, named: photo.name, adventureId: adventureId)
        }
        return AdventureReviewItem(
            kind: .map, itemId: mapId, name: photo.name, page: photo.page, areas: photo.areas, link: link, photoId: photoId
        )
    }
}

#endif
