// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import GeneratorRPG

public extension PdfPageArea {
    /// The places of the paragraphs of the segments `indices` (a stat block, a table). The text reader keeps the places by
    /// section, so a place is one whose block is part of the segment's text. A segment that no block matches has no place.
    static func areas(
        ofSegments indices: some Sequence<Int>, in text: AdventureText, classification: AdventureClassification
    ) -> [PdfPageArea] {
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

    /// The first words of a block are enough to tell that it is part of the segment: the reader may have joined or cut lines
    /// after the region was kept.
    private static var probeLength: Int { 24 }
    /// A shorter block ("1", "TP") turns up in any text: it only counts when it is the whole segment.
    private static var minimumProbeLength: Int { 6 }

    private static func matches(_ blockText: String, in segment: String) -> Bool {
        let block = normalized(blockText)
        guard !block.isEmpty else { return false }
        guard block.count >= minimumProbeLength else { return segment == block }
        return segment.contains(block) || segment.contains(String(block.prefix(probeLength)))
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

#endif
