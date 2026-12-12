// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// Names the maps of a PDF once it is known which pictures are maps (the text, the labels and the on-device model have
/// said so).
///
/// A map is called what it is called in the book, in this order:
/// 1. the level name that stands on the picture (`AdventurePictureAssignment.placement`, already done when the pictures are read);
/// 2. the title printed on the map, the largest horizontal text on it ("Zwergenviertel Kohlesenke");
/// 3. the heading of its level in the text ("Erdgeschoss", "Erste Etage"): when a page has as many maps without a name as
///    level headings, they belong to each other in reading order.
///
/// A map without any of them keeps the name its group or its section gave it.
enum AdventureMapNaming {
    /// A printed title is at least this share of the height of its picture.
    static let minimumTitleHeightShare: CGFloat = 0.03
    /// A printed title is a line: at least this many times as wide as it is high.
    static let minimumTitleAspect: CGFloat = 2
    /// A printed title is at least this many times as high as the median text of its picture, when the picture has at least
    /// `minimumTextsToCompare` texts.
    static let minimumTitleHeightOverMedian: CGFloat = 1.4
    static let minimumTextsToCompare = 3
    static let maximumTitleWords = 6

    /// The heading of a level in the text.
    struct Heading: Equatable {
        var level: AdventureLevelName.Level
        var page: Int
        var sectionIndex: Int
        var regionIndex: Int
    }

    /// `pictures` with the name of every map named by the rules above. A name taken from a title or a heading is the level
    /// name of the picture (`AdventurePicture.levelName`), so the name of the PDF does not go in front of it.
    static func apply(to pictures: [AdventurePicture], text: AdventureText, classification: AdventureClassification) -> [AdventurePicture] {
        var result = pictures
        var unnamed: [Int] = []
        for index in pictures.indices {
            guard case .map = pictures[index].use, pictures[index].levelName == nil, let rect = pictures[index].bounds else { continue }
            if let title = printedTitle(on: rect, page: pictures[index].page, in: text) {
                result[index].name = title
                result[index].levelName = title
            } else {
                unnamed.append(index)
            }
        }
        guard !unnamed.isEmpty else { return result }

        var nextStandaloneMap = max(
            classification.maps.count,
            pictures.compactMap { if case .map(let map) = $0.use { map + 1 } else { nil } }.max() ?? 0
        )
        let headingsByPage = Dictionary(grouping: headings(in: text), by: \.page)
        for (page, indices) in Dictionary(grouping: unnamed, by: { pictures[$0].page }) {
            // As many maps as headings on the page: the n-th map is the n-th heading's. Otherwise nothing says which is which.
            guard let headings = headingsByPage[page], headings.count == indices.count else { continue }
            for (index, heading) in zip(indices.sorted(), headings) {
                result[index].name = heading.level.name
                result[index].levelName = heading.level.name
                if let group = AdventurePictureAssignment.group(of: heading.level, in: text, classification: classification) {
                    result[index].use = .map(map: group)
                } else if case .map(let map) = pictures[index].use, map >= classification.maps.count {
                    result[index].use = .map(map: map)
                } else {
                    result[index].use = .map(map: nextStandaloneMap)
                    nextStandaloneMap += 1
                }
            }
        }
        return result
    }

    // MARK: - Title printed on the map

    /// The largest horizontal text on the picture at `rect` that reads as a title: a label of the picture or a title of the
    /// text that lies within it. Room numbers and legends are small; a rotated label is no line.
    static func printedTitle(on rect: CGRect, page: Int, in text: AdventureText) -> String? {
        var texts: [(text: String, bounds: CGRect)] = []
        for label in text.labels where label.page == page && AdventurePictureAssignment.shares(label.picture, rect) {
            texts.append((label.text, label.bounds))
        }
        let area = rect.insetBy(dx: -3, dy: -3)
        for section in text.sections {
            for region in section.regions where region.isTitle && region.page == page && area.contains(region.bounds) {
                texts.append((region.text, region.bounds))
            }
        }
        // The title stands out from the other texts of the picture: the names of places on an overview map are all alike, and
        // none of them is its title.
        let heights = texts.filter { $0.bounds.width >= $0.bounds.height * minimumTitleAspect }.map(\.bounds.height).sorted()
        let median = heights.isEmpty ? 0 : heights[heights.count / 2]
        let needsToStandOut = heights.count >= minimumTextsToCompare
        var best: (text: String, height: CGFloat)?
        for (raw, bounds) in stacked(texts) {
            let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isTitle(title), bounds.height >= rect.height * minimumTitleHeightShare,
                  bounds.width >= bounds.height * minimumTitleAspect,
                  !needsToStandOut || bounds.height >= median * minimumTitleHeightOverMedian else { continue }
            if best == nil || bounds.height > best!.height { best = (title, bounds.height) }
        }
        return best?.text
    }

    /// A title set in two lines ("Friedhof" over "von Crimlak") is read as two texts: lines of the same height, one under the
    /// other and over the same stretch of the picture are one text, read from the top.
    /// - Returns: `texts` and the texts that stacked lines make; a line that is no part of a title stays a candidate on its own.
    static func stacked(_ texts: [(text: String, bounds: CGRect)]) -> [(text: String, bounds: CGRect)] {
        var groups: [(text: String, bounds: CGRect, count: Int)] = []
        // A line with a number is the label of a room ("1 Foyer" over "2 Konsultation"), no part of a title.
        for current in texts.filter({ !$0.text.contains(where: \.isNumber) }).sorted(by: { $0.bounds.maxY > $1.bounds.maxY }) {
            if let last = groups.last, isStacked(current.bounds, under: last.bounds) {
                groups[groups.count - 1] = (last.text + " " + current.text, last.bounds.union(current.bounds), last.count + 1)
            } else {
                groups.append((current.text, current.bounds, 1))
            }
        }
        return texts + groups.filter { $0.count > 1 }.map { ($0.text, $0.bounds) }
    }

    /// `lower` is the next line of the text that `upper` holds: about the height of its last line, right under it, over the same
    /// stretch.
    static func isStacked(_ lower: CGRect, under upper: CGRect) -> Bool {
        guard lower.height > 0, upper.height > 0 else { return false }
        let ratio = lower.height / upper.height
        guard ratio >= 0.7, ratio <= 1.4 else { return false }
        let gap = upper.minY - lower.maxY
        guard gap >= -lower.height * 0.3, gap <= lower.height * 0.8 else { return false }
        let overlap = min(upper.maxX, lower.maxX) - max(upper.minX, lower.minX)
        return overlap >= min(upper.width, lower.width) * 0.5
    }

    /// Words, mostly letters, no key of a room, starting with a capital: "won Ardell" on a map of the region is the end of a name
    /// of a place that the lettering curves around.
    static func isTitle(_ title: String) -> Bool {
        let words = title.split(whereSeparator: \.isWhitespace)
        let letters = title.filter(\.isLetter).count
        guard (1...maximumTitleWords).contains(words.count), letters >= 6, letters * 10 >= title.count * 7,
              title.first?.isUppercase == true else { return false }
        return AdventurePictureAssignment.key(of: title) == nil
    }

    // MARK: - Headings of levels

    /// The headings of the levels in the text, in reading order: the titles of the sections ("ERDGESCHOSS") and a heading that
    /// the reader took as the start of a paragraph ("ERSTE ETAGE Am Rand der Badewanne …").
    static func headings(in text: AdventureText) -> [Heading] {
        var found: [Heading] = []
        for (sectionIndex, section) in text.sections.enumerated() {
            for (regionIndex, region) in section.regions.enumerated() {
                guard let raw = region.isTitle ? region.text : leadingHeading(of: region.text),
                      let level = AdventureLevelName.label(from: raw) else { continue }
                // The same heading twice on a page (a title read in two pieces) is one.
                if found.contains(where: { $0.page == region.page && $0.level == level }) { continue }
                found.append(Heading(level: level, page: region.page, sectionIndex: sectionIndex, regionIndex: regionIndex))
            }
        }
        return found.sorted { ($0.page, $0.sectionIndex, $0.regionIndex) < ($1.page, $1.sectionIndex, $1.regionIndex) }
    }

    /// The words in capitals that a paragraph starts with, when text in lower case follows them; `nil` otherwise.
    static func leadingHeading(of text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        var count = 0
        for word in words {
            guard word.contains(where: \.isLetter), word.filter(\.isLetter).allSatisfy(\.isUppercase) else { break }
            count += 1
        }
        guard count > 0, count < words.count, count <= AdventureMapRules.maximumLevelTitleWords else { return nil }
        return words.prefix(count).joined(separator: " ")
    }
}

#endif
