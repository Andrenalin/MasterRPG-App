// @copyright André Trettin

import Foundation

extension AdventureText {
    /// Phase 2 of "New Adventure from PDF": every paragraph of the sections labelled as adventure
    /// text, character (stat block), table or map (key of one level). Nothing is added or left out:
    /// the segments hold the paragraphs of the sections, in order.
    public func classified() -> AdventureClassification {
        AdventureTextClassifier.classify(self)
    }
}

/// Labels the paragraphs of the sections with rules (no model): stat blocks by their labels,
/// tables by the numbers in front of their rows, maps by the titles of levels and rooms. A paragraph
/// that is a stat block is no table, and a table is no map; what is left in a map's sections is the
/// map, what is left elsewhere is adventure.
enum AdventureTextClassifier {
    private struct Paragraph {
        var section: Int
        var text: String
        var kind: AdventureTextKind = .adventure
        var confidence = 0.5
        var evidence: [String] = []
        var name: String?
        /// Paragraphs of one run (a stat block, a table) are one segment, even across a section.
        var run: Int?
    }

    static func classify(_ text: AdventureText) -> AdventureClassification {
        let sections = text.sections
        let maps = AdventureMapRules.groups(in: sections)
        var mapOfSection: [Int: Int] = [:]
        for (mapIndex, group) in maps.enumerated() {
            for section in group.sectionIndices { mapOfSection[section] = mapIndex }
        }

        var paragraphs: [Paragraph] = []
        for (index, section) in sections.enumerated() {
            for part in section.paragraphs {
                paragraphs.append(Paragraph(section: index, text: part))
            }
        }

        var nextRun = 0
        markCharacters(&paragraphs, sections: sections, nextRun: &nextRun)
        markTables(&paragraphs, sections: sections, nextRun: &nextRun)

        for index in paragraphs.indices where paragraphs[index].kind == .adventure {
            if let mapIndex = mapOfSection[paragraphs[index].section] {
                paragraphs[index].kind = .map
                paragraphs[index].confidence = maps[mapIndex].evidence == ["level title"] ? 0.9 : 0.7
                paragraphs[index].evidence = maps[mapIndex].evidence
            }
        }
        let built = segments(from: paragraphs, mapOfSection: mapOfSection)
        var paragraphSegments = [[Int]](repeating: [], count: sections.count)
        for (paragraph, segment) in zip(paragraphs, built.segmentOfParagraph) {
            paragraphSegments[paragraph.section].append(segment)
        }
        return AdventureClassification(segments: built.segments, maps: maps, paragraphSegments: paragraphSegments)
    }

    // MARK: - Stat blocks

    private static func markCharacters(_ paragraphs: inout [Paragraph], sections: [AdventureTextSection], nextRun: inout Int) {
        let texts = paragraphs.map(\.text)
        let sectionOf = paragraphs.map(\.section)
        let runs = AdventureStatBlockRules.runs(in: texts, sections: sectionOf) { section, labelCount in
            let title = sections[section].title
            // No name in it (empty, or numbers: the values of a stat block set large enough to be read as a heading).
            return !hasName(title) || (labelCount < AdventureStatBlockRules.minimumLabels && isCreatureTitle(title))
        }
        for run in runs {
            var end = run.range.upperBound
            let section = sectionOf[run.range.upperBound]
            // The creature is named by the last titled section of the run (an untitled one that
            // follows is the stat block going on after a page or column break).
            let titled = Set(sectionOf[run.range]).sorted().last { hasName(sections[$0].title) }
            let titledStart = titled.flatMap { sectionOf.firstIndex(of: $0) } ?? run.range.lowerBound
            let startsSection = run.range.lowerBound - titledStart < AdventureStatBlockRules.leadingParagraphs
            if startsSection {
                // The entry of a creature: what follows the numbers (abilities, loot) is part of it.
                while end + 1 < paragraphs.count, sectionOf[end + 1] == section { end += 1 }
                // Sections with no name after it (values read as a heading, a break of the page) are its continuation.
                while end + 1 < paragraphs.count, !hasName(sections[sectionOf[end + 1]].title) {
                    let next = sectionOf[end + 1]
                    while end + 1 < paragraphs.count, sectionOf[end + 1] == next { end += 1 }
                }
            } else {
                while end + 1 < paragraphs.count, sectionOf[end + 1] == section, AdventureStatBlockRules.isAbility(texts[end + 1]) { end += 1 }
            }
            let creature = startsSection ? titled.flatMap { name(of: sections[$0].title) } : nil
            let labels = run.labels.sorted()
            let evidence = ["\(labels.count) stat labels: \(labels.prefix(8).joined(separator: ", "))"]
            for index in run.range.lowerBound...end where paragraphs[index].kind == .adventure {
                paragraphs[index].kind = .character
                paragraphs[index].confidence = min(1, 0.5 + Double(labels.count) * 0.06)
                paragraphs[index].evidence = evidence
                paragraphs[index].name = creature
                paragraphs[index].run = nextRun
            }
            nextRun += 1
        }
    }

    /// The title has a letter in it: a title of numbers ("15 18") is the values of a stat block.
    private static func hasName(_ title: String) -> Bool {
        title.contains(where: \.isLetter)
    }

    /// The title as a name, or `nil` when it is none: no letters, or so many words that it is the headings of a
    /// contents list that the reader joined.
    private static func name(of title: String) -> String? {
        hasName(title) && title.split(separator: " ").count <= maximumNameWords ? title : nil
    }

    static let maximumNameWords = 8

    /// A short title with no sentence in it: the name of a creature put between its labels and values.
    private static func isCreatureTitle(_ title: String) -> Bool {
        title.split(separator: " ").count <= 6 && !AdventureTextCleaner.endsSentence(title)
    }

    // MARK: - Tables

    private static func markTables(_ paragraphs: inout [Paragraph], sections: [AdventureTextSection], nextRun: inout Int) {
        // Tables are found within one section: the numbers of the next section are another table.
        var start = 0
        while start < paragraphs.count {
            var end = start
            while end + 1 < paragraphs.count, paragraphs[end + 1].section == paragraphs[start].section { end += 1 }
            let range = start...end
            let title = sections[paragraphs[start].section].title
            let texts = range.map { paragraphs[$0].kind == .adventure ? paragraphs[$0].text : "" }
            let hints = texts.map { _ in AdventureTableRules.hasHint(title) }
            let marks = AdventureTableRules.marks(in: texts, hints: hints)
            var runStart: Int?
            for (offset, index) in range.enumerated() {
                guard let mark = marks[offset], paragraphs[index].kind == .adventure else {
                    runStart = nil
                    continue
                }
                if runStart == nil {
                    runStart = index
                    nextRun += 1
                }
                paragraphs[index].kind = .table
                paragraphs[index].confidence = mark.confidence
                paragraphs[index].evidence = [mark.evidence]
                paragraphs[index].name = name(of: title)
                paragraphs[index].run = nextRun - 1
            }
            start = end + 1
        }
    }

    // MARK: - Segments

    private static func segments(
        from paragraphs: [Paragraph], mapOfSection: [Int: Int]
    ) -> (segments: [AdventureTextSegment], segmentOfParagraph: [Int]) {
        var segments: [AdventureTextSegment] = []
        var segmentOfParagraph: [Int] = []
        var previous: Paragraph?
        for paragraph in paragraphs {
            let continues: Bool
            if let previous, previous.kind == paragraph.kind {
                if let run = paragraph.run { continues = previous.run == run } else { continues = previous.run == nil && previous.section == paragraph.section }
            } else {
                continues = false
            }
            if continues, !segments.isEmpty {
                segments[segments.count - 1].text += "\n\n" + paragraph.text
                segments[segments.count - 1].sectionRange = segments[segments.count - 1].sectionRange.lowerBound...paragraph.section
            } else {
                segments.append(AdventureTextSegment(
                    kind: paragraph.kind,
                    text: paragraph.text,
                    sectionRange: paragraph.section...paragraph.section,
                    name: paragraph.name,
                    mapIndex: paragraph.kind == .map ? mapOfSection[paragraph.section] : nil,
                    confidence: paragraph.confidence,
                    evidence: paragraph.evidence
                ))
            }
            segmentOfParagraph.append(segments.count - 1)
            previous = paragraph
        }
        return (segments, segmentOfParagraph)
    }
}
