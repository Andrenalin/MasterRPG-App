// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// Finds the chapters on character creation and level-up, in code: by the outline of the PDF, else by the headings of the
/// text. Pure, so it is tested.
public enum RulePdfChapterFinder {
    /// The most pages a chapter is read to when only its heading is known.
    static let maximumPages = 8
    /// The most letters of a chapter that are read: what a model can take in one request.
    static let maximumLength = 45_000

    /// The chapters of the book, at most one of each kind, in the order of `RulePdfChapterKind`.
    public static func chapters(outline: [RulePdfOutlineEntry], text: AdventureText) -> [RulePdfChapter] {
        let paragraphs = paragraphs(of: text)
        return RulePdfChapterKind.allCases.compactMap { kind in
            chapter(of: kind, outline: outline, paragraphs: paragraphs) ?? chapter(of: kind, paragraphs: paragraphs)
        }
    }

    /// The titles and paragraphs of the text in reading order. A part that a break cut off is a further place of the
    /// paragraph it was joined to.
    static func paragraphs(of text: AdventureText) -> [RulePdfParagraph] {
        var result: [RulePdfParagraph] = []
        for section in text.sections {
            for region in section.regions {
                let place = RulePdfPlace(page: region.page, bounds: region.bounds)
                if region.isContinuation, !result.isEmpty {
                    result[result.count - 1].places.append(place)
                    continue
                }
                let words = region.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !words.isEmpty else { continue }
                result.append(RulePdfParagraph(text: words, isTitle: region.isTitle, places: [place]))
            }
        }
        return result
    }

    // MARK: - By the outline

    private static func chapter(
        of kind: RulePdfChapterKind, outline: [RulePdfOutlineEntry], paragraphs: [RulePdfParagraph]
    ) -> RulePdfChapter? {
        let candidates = outline.enumerated().compactMap { index, entry in
            rank(of: entry.title, for: kind).map { (rank: $0, level: entry.level, index: index) }
        }
        guard let best = candidates.min(by: { ($0.rank, $0.level, $0.index) < ($1.rank, $1.level, $1.index) }) else { return nil }
        let entry = outline[best.index]
        // The chapter ends where the next entry of its level or a higher one starts.
        let next = outline[(best.index + 1)...].first { $0.level <= entry.level && $0.page >= entry.page }

        let start = paragraphs.firstIndex { $0.isTitle && $0.page == entry.page && isSameTitle($0.text, entry.title) }
            ?? paragraphs.firstIndex { $0.page >= entry.page }
        guard let start else { return nil }
        var end = paragraphs.count
        if let next {
            if let title = paragraphs.indices.dropFirst(start + 1).first(where: {
                paragraphs[$0].isTitle && paragraphs[$0].page == next.page && isSameTitle(paragraphs[$0].text, next.title)
            }) {
                end = title
            } else {
                // The next title was not read as one: the chapter ends before its page, or with it when both share one.
                let limit = max(next.page, entry.page + 1)
                end = paragraphs.indices.dropFirst(start).first { paragraphs[$0].page >= limit } ?? end
            }
        } else {
            end = paragraphs.indices.dropFirst(start).first { paragraphs[$0].page >= entry.page + maximumPages } ?? end
        }
        return made(kind: kind, title: entry.title, paragraphs: paragraphs[start..<end])
    }

    // MARK: - By the headings

    private static func chapter(of kind: RulePdfChapterKind, paragraphs: [RulePdfParagraph]) -> RulePdfChapter? {
        let candidates = paragraphs.indices.compactMap { index -> (rank: Int, chapter: RulePdfChapter)? in
            let heading = paragraphs[index]
            guard heading.isTitle, let rank = rank(of: heading.text, for: kind) else { return nil }
            let height = heading.places.first?.bounds.height ?? 0
            // It ends at the next heading as large as this one, or larger; its own title again is the running head of
            // the following pages.
            let end = endOfRunningHead(heading, from: index, in: paragraphs) ?? paragraphs.indices.dropFirst(index + 1).first { other in
                let paragraph = paragraphs[other]
                if paragraph.page >= heading.page + maximumPages { return true }
                return paragraph.isTitle && (paragraph.places.first?.bounds.height ?? 0) >= height * 0.95
                    && normalized(paragraph.text) != normalized(heading.text)
            } ?? paragraphs.count
            guard let chapter = made(kind: kind, title: heading.text, paragraphs: paragraphs[index..<end]) else { return nil }
            return (rank, chapter)
        }
        // The heading that says it best, of those the one with the most text: a line in the contents has none.
        return candidates.min { left, right in
            (left.rank, -length(of: left.chapter.paragraphs)) < (right.rank, -length(of: right.chapter.paragraphs))
        }?.chapter
    }

    /// Where a chapter ends whose title heads its first pages: with the last page under that head. A book sets the
    /// headings inside such a chapter as large as its title, or larger. `nil` when the title is no running head.
    private static func endOfRunningHead(_ heading: RulePdfParagraph, from index: Int, in paragraphs: [RulePdfParagraph]) -> Int? {
        let title = normalized(heading.text)
        func isHead(of page: Int) -> Bool {
            guard let first = paragraphs.first(where: { $0.page == page }) else { return false }
            return first.isTitle && normalized(first.text) == title
        }
        guard isHead(of: heading.page), isHead(of: heading.page + 1) else { return nil }
        var last = heading.page + 1
        while last + 1 < heading.page + maximumPages, isHead(of: last + 1) { last += 1 }
        return paragraphs.indices.dropFirst(index + 1).first { paragraphs[$0].page > last } ?? paragraphs.count
    }

    private static func made(kind: RulePdfChapterKind, title: String, paragraphs: ArraySlice<RulePdfParagraph>) -> RulePdfChapter? {
        var kept: [RulePdfParagraph] = []
        var length = 0
        var isCut = false
        for paragraph in paragraphs {
            length += paragraph.text.count
            if length > maximumLength {
                isCut = true
                break
            }
            kept.append(paragraph)
        }
        // A title alone is no chapter.
        guard kept.contains(where: { !$0.isTitle }) else { return nil }
        return RulePdfChapter(kind: kind, title: title.trimmingCharacters(in: .whitespacesAndNewlines), paragraphs: kept, isCut: isCut)
    }

    private static func length(of paragraphs: [RulePdfParagraph]) -> Int {
        paragraphs.reduce(0) { $0 + $1.text.count }
    }

    // MARK: - Titles

    /// Titles that say it wherever they stand in a heading.
    private static func phrases(for kind: RulePdfChapterKind) -> [String] {
        switch kind {
        case .creation:
            [
                "charaktererschaffung", "charaktererstellung", "charaktererzeugung", "charaktergenerierung", "heldenerschaffung",
                "charakter erschaffen", "charakter erschaffung", "charakter erstellen", "helden erschaffen", "character creation",
                "creating a character",
                "creating characters", "creating your character", "character generation", "making a character",
                "building a character", "สร้างตัวละคร"
            ]
        case .levelUp:
            [
                "stufenaufstieg", "stufenanstieg", "level up", "leveling up", "levelling up", "level advancement",
                "character advancement", "gaining levels", "charakterentwicklung", "เลื่อนระดับ"
            ]
        }
    }

    /// Titles that say it only as the whole heading or its start: "Experience", not "Experienced Foes".
    private static func words(for kind: RulePdfChapterKind) -> [String] {
        switch kind {
        case .creation: []
        case .levelUp: ["aufstieg", "erfahrung", "advancement", "experience", "steigerung", "leveling", "levelling", "ค่าประสบการณ์"]
        }
    }

    /// How well a heading names the chapter (smaller is better); `nil` when it does not.
    static func rank(of title: String, for kind: RulePdfChapterKind) -> Int? {
        let title = normalized(title)
        guard !title.isEmpty else { return nil }
        let phrases = phrases(for: kind)
        if phrases.contains(where: { title.contains($0) }) { return 0 }
        let words = words(for: kind)
        for word in words {
            if title == word { return 1 }
            if ["und", "and", "&"].contains(where: { title.hasPrefix("\(word) \($0) ") }) { return 2 }
        }
        return nil
    }

    private static func isSameTitle(_ text: String, _ title: String) -> Bool {
        let text = normalized(text)
        let title = normalized(title)
        return !text.isEmpty && !title.isEmpty && (text == title || text.hasPrefix(title) || title.hasPrefix(text))
    }

    /// In lower case, without a number or "Chapter 3:" in front and with single spaces.
    static func normalized(_ title: String) -> String {
        var words = title.lowercased().split { $0.isWhitespace || $0 == "-" }.map(String.init)
        if let first = words.first, ["kapitel", "chapter", "teil", "part"].contains(first), words.count > 2 {
            words.removeFirst(2)
        }
        if let first = words.first, words.count > 1, first.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" }) {
            words.removeFirst()
        }
        return words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "&")))
    }
}

#endif
