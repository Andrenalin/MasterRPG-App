// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// A stat block that the PDF sets as a picture is the Character's values, not a portrait of it.
@Suite("Adventure stat block picture")
struct AdventureStatBlockPictureTests {
    private let report = AdventureTextReport(
        pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )

    /// A section "Luftelementardiener" whose text lies at `regionBounds` on page 2, classified as a stat block.
    private func adventure(regionBounds: CGRect) -> (AdventureText, AdventureClassification) {
        var section = AdventureTextSection(
            title: "Luftelementardiener", content: "KÖR: 5 AGI: 5 GEI: 2 ST: 2 BE: 0 VE: 2 Anfällig: Erhält doppelten Schaden durch Erd- und Felsangriffe.",
            firstPage: 2, lastPage: 2
        )
        section.regions = [AdventureTextRegion(page: 2, bounds: regionBounds, text: section.content, isTitle: false)]
        let segment = AdventureTextSegment(
            kind: .character, text: section.content, sectionRange: 0...0, name: "Luftelementardiener", mapIndex: nil, confidence: 1, evidence: []
        )
        return (AdventureText(sections: [section], report: report, labels: []), AdventureClassification(segments: [segment], maps: []))
    }

    @Test("A picture that holds the text of the stat block is the stat block, not its portrait")
    func statBlockPicture() {
        let picture = CGRect(x: 320, y: 557, width: 231, height: 250)
        let (text, classification) = adventure(regionBounds: CGRect(x: 330, y: 570, width: 210, height: 220))

        let placement = AdventurePictureAssignment.placement(of: picture, page: 2, in: text, classification: classification)

        #expect(placement.use == .character(segment: 0))
        #expect(placement.isStatBlockPicture)
    }

    @Test("A picture next to the text of the stat block is the portrait of the creature")
    func portrait() {
        let picture = CGRect(x: 320, y: 557, width: 231, height: 250)
        let (text, classification) = adventure(regionBounds: CGRect(x: 50, y: 570, width: 210, height: 220))

        let placement = AdventurePictureAssignment.placement(of: picture, page: 2, in: text, classification: classification)

        #expect(placement.use == .character(segment: 0))
        #expect(!placement.isStatBlockPicture)
    }
}
