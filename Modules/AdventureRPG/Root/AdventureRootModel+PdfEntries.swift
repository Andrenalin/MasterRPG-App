// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

/// What an import made out of a part of the text of a PDF: a Map, a Table or a Character. The Adventure keeps no text of
/// it, only a link.
struct AdventurePdfPiece: Equatable {
    enum Kind: Equatable {
        case map, table, character
    }

    var kind: Kind
    /// The name of the Map, Table or Character: the title of the entry that links to it.
    var name: String
    /// The link to it, in markdown.
    var link: String
    /// The section whose place the entry takes.
    var sectionIndex: Int
    /// The sections that are gone from the Adventure: all the sections of a level, its rooms are on the Map.
    var removedSections: Set<Int> = []
    /// The segments of the classification whose paragraphs are gone from the Adventure: the stat block, the table.
    var removedSegments: Set<Int> = []
}

extension AdventureRootModel {
    /// The entries of an Adventure made from a PDF.
    ///
    /// A section is an entry: its title is the name, its text the content. What became a Map, a Table or a Character is not
    /// text of the Adventure any more:
    /// - The sections of a level are one entry, named like the Map, whose content is the link to the Map (the rooms are on
    ///   the Map). Links of the pictures, tables and creatures of those sections follow the link to the Map.
    /// - The paragraphs of a table or a stat block are left out of their section; the story of the section stays. Each
    ///   Table and Character has an entry of its own after it, named like it, whose content is the link.
    /// - A Map or Table whose name the entry before it mentions has no entry of its own: its link is added to that entry.
    ///
    /// The links of the pictures of a section end its entry; when nothing of the section is left they go to the entry that
    /// took its place.
    ///
    /// The tests read the entries so; the import takes `importedEntryDrafts`.
    static func importedEntries(
        text: AdventureText, classification: AdventureClassification, pictureLinks: [Int: [String]], pieces: [AdventurePdfPiece]
    ) -> [AdventureEntryModel] {
        importedEntryDrafts(text: text, classification: classification, pictureLinks: pictureLinks, pieces: pieces).map(\.entry)
    }

    /// `importedEntries` with the section each entry's text comes from: `nil` for an entry that only holds the link to a Map,
    /// Table or Character.
    static func importedEntryDrafts(
        text: AdventureText, classification: AdventureClassification, pictureLinks: [Int: [String]], pieces: [AdventurePdfPiece]
    ) -> [(entry: AdventureEntryModel, sectionIndex: Int?)] {
        struct Draft {
            var name: String
            var text: String
            var links: [String]
            var sectionIndex: Int?
        }
        // In the order of the text; in one section the Map first (what else the section holds is linked from its entry), then
        // the pieces in the order of their paragraphs.
        let ordered = pieces.enumerated().sorted { left, right in
            let (leftPiece, rightPiece) = (left.element, right.element)
            if leftPiece.sectionIndex != rightPiece.sectionIndex { return leftPiece.sectionIndex < rightPiece.sectionIndex }
            if (leftPiece.kind == .map) != (rightPiece.kind == .map) { return leftPiece.kind == .map }
            let leftSegment = leftPiece.removedSegments.min() ?? Int.max
            let rightSegment = rightPiece.removedSegments.min() ?? Int.max
            return leftSegment != rightSegment ? leftSegment < rightSegment : left.offset < right.offset
        }.map(\.element)
        let removedSegments = Set(pieces.flatMap(\.removedSegments))
        var levelOfSection: [Int: Int] = [:]
        for (index, piece) in ordered.enumerated() where piece.kind == .map {
            for section in piece.removedSections { levelOfSection[section] = levelOfSection[section] ?? index }
        }

        var drafts: [Draft] = []
        // The draft each map piece's link ended up in, for what the sections of its level add to it.
        var draftOfLevel: [Int: Int] = [:]
        var carried: [String] = []

        func add(_ links: [String], afterLeaving section: Int) {
            guard !links.isEmpty else { return }
            if let level = levelOfSection[section], let draft = draftOfLevel[level] {
                drafts[draft].links += links
            } else if !drafts.isEmpty {
                drafts[drafts.count - 1].links += links
            } else {
                carried += links
            }
        }
        func append(_ draft: Draft) {
            drafts.append(draft)
            if !carried.isEmpty {
                drafts[drafts.count - 1].links += carried
                carried = []
            }
        }

        let coverPage = text.sections.map(\.firstPage).min()
        for (index, section) in text.sections.enumerated() {
            var storyLinks = pictureLinks[index] ?? []
            // Boxes next to a stat block ("Erfahrungspunkte: …"): entries of their own, behind the entry of the creature.
            var boxDrafts: [Draft] = []
            if !levelOfSection.keys.contains(index) {
                let paragraphs = classification.paragraphs(ofSection: index, in: text)
                let kept = paragraphs.filter { !removedSegments.contains($0.segmentIndex) }
                if kept.count == paragraphs.count {
                    append(Draft(name: entryName(of: section, coverPage: coverPage), text: section.content, links: storyLinks, sectionIndex: index))
                    storyLinks = []
                } else if !kept.isEmpty {
                    var story: [String] = []
                    var boxes: [(name: String, paragraphs: [String])] = []
                    var followsCreature = false
                    for paragraph in paragraphs {
                        if removedSegments.contains(paragraph.segmentIndex) {
                            followsCreature = classification.segments[paragraph.segmentIndex].kind == .character
                            continue
                        }
                        if followsCreature, let name = boxHeading(paragraph.text) {
                            boxes.append((name, []))
                        } else if followsCreature || boxes.isEmpty {
                            story.append(paragraph.text)
                        } else {
                            boxes[boxes.count - 1].paragraphs.append(paragraph.text)
                        }
                        followsCreature = false
                    }
                    if !story.isEmpty {
                        append(Draft(name: entryName(of: section, coverPage: coverPage), text: story.joined(separator: "\n\n"), links: storyLinks, sectionIndex: index))
                        storyLinks = []
                    }
                    boxDrafts = boxes.map { Draft(name: $0.name, text: $0.paragraphs.joined(separator: "\n\n"), links: [], sectionIndex: index) }
                }
            }
            for (level, piece) in ordered.enumerated() where piece.sectionIndex == index {
                // A creature or table in the rooms of a level is linked from the entry of the level.
                if piece.kind != .map, let owner = levelOfSection[index], let draft = draftOfLevel[owner] {
                    drafts[draft].links.append(piece.link)
                    continue
                }
                // The entry before: does its text mention the Map or Table?
                let before = drafts.count - 1
                if piece.kind != .character, before >= 0, mentions(drafts[before].text, name: piece.name) {
                    drafts[before].links.append(piece.link)
                    if piece.kind == .map { draftOfLevel[level] = before }
                } else {
                    append(Draft(name: piece.name, text: "", links: [piece.link]))
                    if piece.kind == .map { draftOfLevel[level] = drafts.count - 1 }
                }
            }
            boxDrafts.forEach(append)
            add(storyLinks, afterLeaving: index)
        }
        return drafts.map {
            (AdventureEntryModel(id: UUID(), name: $0.name, content: entryContent(text: $0.text, links: $0.links)), $0.sectionIndex)
        }
    }

    /// The heading of a box: one short line that ends in a colon ("Erfahrungspunkte:"), as its name; `nil` for any other text.
    static func boxHeading(_ text: String) -> String? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasSuffix(":"), !line.contains("\n"), line.first?.isUppercase == true else { return nil }
        let name = line.dropLast().trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.split(separator: " ").count <= maximumBoxHeadingWords, !name.contains(":") else { return nil }
        return name
    }

    /// The heading of a box has at most this many words.
    static let maximumBoxHeadingWords = 4

    /// Whether `text` mentions the Map or Table `name`: the whole name, or its last part when the name is "PDF – Level".
    static func mentions(_ text: String, name: String) -> Bool {
        guard !text.isEmpty else { return false }
        var keys = [name]
        if let last = name.components(separatedBy: " – ").last { keys.append(last) }
        return keys.contains { key in
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count >= minimumMentionLength && text.localizedStandardContains(trimmed)
        }
    }

    /// A shorter name is not looked for in the text before: it would match by chance.
    static let minimumMentionLength = 4
}

#endif
