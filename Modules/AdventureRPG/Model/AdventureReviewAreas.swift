// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import GeneratorRPG
import PdfRPG

/// Where on its pages the text of an import was found, for the review to mark. Pure: it works on the regions the text reader
/// kept for every block.
enum AdventureReviewAreas {
    /// The places of the paragraphs of the segments `indices` (a stat block, a table). A segment that no block matches has no
    /// place; the review then shows its page without a mark.
    static func areas(ofSegments indices: some Sequence<Int>, in text: AdventureText, classification: AdventureClassification) -> [PdfPageArea] {
        var areas: [PdfPageArea] = []
        for index in indices where classification.segments.indices.contains(index) {
            let segment = classification.segments[index]
            let whole = normalized(segment.text)
            for sectionIndex in segment.sectionRange where text.sections.indices.contains(sectionIndex) {
                for region in text.sections[sectionIndex].regions where !region.isTitle && matches(region.text, in: whole) {
                    areas.append(PdfPageArea(page: region.page, rect: region.bounds))
                }
            }
        }
        return areas
    }

    /// The places of the title and the paragraphs of the sections `indices`.
    static func areas(ofSections indices: some Sequence<Int>, in text: AdventureText) -> [PdfPageArea] {
        indices.filter { text.sections.indices.contains($0) }.flatMap { index in
            text.sections[index].regions.map { PdfPageArea(page: $0.page, rect: $0.bounds) }
        }
    }

    /// The text of the sections `indices` as the Adventure would have it: each title above its content.
    static func text(ofSections indices: some Sequence<Int>, in text: AdventureText) -> String {
        indices.filter { text.sections.indices.contains($0) }.compactMap { index in
            let section = text.sections[index]
            let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = [title, section.content].filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }.joined(separator: "\n\n")
    }

    /// The text of the segments `indices`.
    static func text(ofSegments indices: some Sequence<Int>, classification: AdventureClassification) -> String {
        indices.filter { classification.segments.indices.contains($0) }.map { classification.segments[$0].text }.joined(separator: "\n\n")
    }

    /// The first words of a block are enough to tell that it is part of the segment: the reader may have joined or cut lines
    /// after the region was kept.
    private static let probeLength = 24

    private static func matches(_ blockText: String, in segment: String) -> Bool {
        let block = normalized(blockText)
        guard !block.isEmpty else { return false }
        return segment.contains(block) || segment.contains(String(block.prefix(probeLength)))
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

#endif
