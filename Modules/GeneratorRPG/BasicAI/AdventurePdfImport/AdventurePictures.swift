// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a picture of the PDF is for.
public enum AdventurePictureUse: Sendable, Equatable {
    /// Illustration or handout of the story: the Adventure links to it.
    case adventure
    /// The portrait of the creature of `AdventureClassification.segments[segment]`.
    case character(segment: Int)
    /// The picture of the map of `AdventureClassification.maps[map]`.
    case map(map: Int)
}

/// A picture of the PDF, ready to become a photo.
public struct AdventurePicture: Sendable, Equatable {
    public init(
        page: Int, name: String, caption: String? = nil, sectionIndex: Int? = nil, use: AdventurePictureUse = .adventure,
        pixelWidth: Int, pixelHeight: Int, data: Data, bounds: CGRect? = nil, levelName: String? = nil
    ) {
        self.page = page
        self.name = name
        self.caption = caption
        self.sectionIndex = sectionIndex
        self.use = use
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.data = data
        self.bounds = bounds
        self.levelName = levelName
    }

    /// Where the picture is drawn on its page, in PDF coordinates; `nil` when it is not known.
    public internal(set) var bounds: CGRect?
    /// The level the picture shows as a map of it labels it ("Erdgeschoss", "1. Stock"). A picture with a level name is
    /// named by it, without the name of the PDF in front.
    public internal(set) var levelName: String?

    /// 1-based.
    public internal(set) var page: Int
    /// What the photo is called, without the name of the PDF: the caption next to the picture, else
    /// the title of its section.
    public internal(set) var name: String
    /// The caption found next to the picture, if any.
    public internal(set) var caption: String?
    /// Index into `AdventureText.sections` of the section the picture sits in; `nil` when the PDF
    /// has no text.
    public internal(set) var sectionIndex: Int?
    public internal(set) var use: AdventurePictureUse
    public internal(set) var pixelWidth: Int
    public internal(set) var pixelHeight: Int
    /// The picture as a JPEG file.
    public internal(set) var data: Data
}

/// Puts the pictures of an adventure PDF with the text: which section each sits in, what it is
/// called, and what it is for. Pure: it works on where things are on the page.
enum AdventurePictureAssignment {
    /// A caption has at most this many words.
    static let maximumCaptionWords = 8
    static let maximumCaptionCharacters = 80
    static let minimumCaptionLetters = 8
    /// A name has at most this many characters; a longer one is cut at a word.
    static let maximumNameCharacters = 60
    /// A caption is at most this far (points) from the picture.
    static let maximumCaptionGap: CGFloat = 28
    /// A caption lies under or over at least this share of its own width within the picture's width.
    static let minimumCaptionOverlap: CGFloat = 0.5

    struct Placement: Equatable {
        var sectionIndex: Int?
        var caption: String?
        var name: String
        var use: AdventurePictureUse
        /// The level the picture is labelled with, when it is a map of a level.
        var levelName: String?
    }

    /// - Parameter standaloneMaps: how many maps without a text of their own were made before this picture: a map that
    ///   the labels name but whose level the text has no title for gets the next index after those of the text's maps
    ///   (`AdventureClassification.maps`), so it is no group and takes no text away from the Adventure.
    static func placement(
        of rect: CGRect, page: Int, in text: AdventureText, classification: AdventureClassification, standaloneMaps: Int = 0
    ) -> Placement {
        let sectionIndex = section(of: rect, page: page, in: text.sections)
        let caption = caption(for: rect, page: page, in: text.sections)
        // The room numbers on a picture tell its group surely; only a picture without them is looked at for a level name.
        // A picture that a level name stands on is the map of that level, whatever the text around it is.
        if map(shownBy: rect, page: page, in: text, classification: classification) == nil,
           let level = level(labelling: rect, page: page, in: text) {
            let map = group(of: level, in: text, classification: classification) ?? classification.maps.count + standaloneMaps
            return Placement(sectionIndex: sectionIndex, caption: caption, name: level.name, use: .map(map: map), levelName: level.name)
        }
        let use: AdventurePictureUse = if let map = map(shownBy: rect, page: page, in: text, classification: classification) {
            .map(map: map)
        } else {
            sectionIndex.map { use(ofSection: $0, classification: classification) } ?? .adventure
        }
        let name = name(caption: caption, sectionIndex: sectionIndex, page: page, use: use, text: text, classification: classification)
        return Placement(sectionIndex: sectionIndex, caption: caption, name: name, use: use)
    }

    // MARK: - Level by its label

    /// The picture is the map of a level when the label of that level stands on it and covers most of it: a picture
    /// that holds the name of a level and little else.
    static let minimumLabelledShare: CGFloat = 0.8

    /// The level that a label of `text` names on the picture at `rect`, the first one in reading order.
    static func level(labelling rect: CGRect, page: Int, in text: AdventureText) -> AdventureLevelName.Level? {
        for label in text.labels where label.page == page && shares(label.picture, rect) {
            if let level = AdventureLevelName.label(from: label.text) { return level }
        }
        return nil
    }

    /// Whether `first` and `second` are the same picture: their overlap is at least `minimumLabelledShare` of the larger.
    static func shares(_ first: CGRect, _ second: CGRect) -> Bool {
        let overlap = first.intersection(second)
        guard !overlap.isNull else { return false }
        let larger = max(first.width * first.height, second.width * second.height)
        return larger > 0 && overlap.width * overlap.height / larger >= minimumLabelledShare
    }

    /// The group of `AdventureClassification.maps` whose first section is titled with the level, `nil` without one.
    static func group(of level: AdventureLevelName.Level, in text: AdventureText, classification: AdventureClassification) -> Int? {
        classification.maps.indices.first { index in
            guard let first = classification.maps[index].sectionIndices.first, text.sections.indices.contains(first) else { return false }
            return AdventureLevelName.title(text.sections[first].title, names: level)
        }
    }

    // MARK: - Section

    /// The section with the text closest to the picture on its page. Without text on the page, the
    /// last section that starts before it.
    static func section(of rect: CGRect, page: Int, in sections: [AdventureTextSection]) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, section) in sections.enumerated() {
            for region in section.regions where region.page == page {
                let distance = distance(from: rect, to: region.bounds)
                if best == nil || distance < best!.distance { best = (index, distance) }
            }
        }
        if let best { return best.index }
        if let covering = sections.lastIndex(where: { $0.firstPage <= page && $0.lastPage >= page }) { return covering }
        return sections.lastIndex(where: { $0.firstPage <= page })
    }

    static func distance(from first: CGRect, to second: CGRect) -> CGFloat {
        let dx = max(0, max(first.minX - second.maxX, second.minX - first.maxX))
        let dy = max(0, max(first.minY - second.maxY, second.minY - first.maxY))
        return dx + dy
    }

    // MARK: - Caption

    static func caption(for rect: CGRect, page: Int, in sections: [AdventureTextSection]) -> String? {
        var best: (text: String, gap: CGFloat, isBelow: Bool)?
        for section in sections {
            for region in section.regions where region.page == page && !region.isTitle {
                guard let text = captionText(region.text) else { continue }
                let bounds = region.bounds
                let overlap = max(0, min(bounds.maxX, rect.maxX) - max(bounds.minX, rect.minX))
                guard bounds.width > 0, overlap / bounds.width >= minimumCaptionOverlap else { continue }
                // Below the picture (smaller y) or over it; text on the picture is a label.
                let below = rect.minY - bounds.maxY
                let above = bounds.minY - rect.maxY
                let gap: CGFloat
                let isBelow: Bool
                if below >= -2 { gap = below; isBelow = true } else if above >= -2 { gap = above; isBelow = false } else { continue }
                guard gap <= maximumCaptionGap else { continue }
                // The closest wins; a caption under the picture wins over one over it.
                if let current = best, current.isBelow == isBelow ? current.gap <= gap : current.isBelow { continue }
                best = (text, gap, isBelow)
            }
        }
        return best?.text
    }

    /// `text` as a caption, or `nil` when it reads like a paragraph.
    static func captionText(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumCaptionCharacters, !trimmed.contains("\n") else { return nil }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
        guard words.count <= maximumCaptionWords else { return nil }
        // Stat labels ("GH: 3 GK: gr"), numbers, credit lines and the like are no captions.
        let letters = trimmed.filter(\.isLetter).count
        guard letters >= minimumCaptionLetters, !trimmed.hasPrefix("(c)"), !trimmed.hasPrefix("©") else { return nil }
        if trimmed.contains(where: \.isNumber) || trimmed.contains(":") { return nil }
        // A sentence ends with a full stop; a caption rarely does, and has no second sentence.
        if trimmed.dropLast().contains(". ") { return nil }
        if trimmed.hasSuffix(".") && words.count > 4 { return nil }
        let caption = trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed
        return caption.isEmpty ? nil : caption
    }

    // MARK: - Map by its labels

    /// A picture is the map of a level when at least this many of its labels are keys of the level's rooms.
    static let minimumSharedKeys = 3

    /// The map (`AdventureClassification.maps`) whose room keys the picture shows as labels
    /// (`AdventureText.labels`): two levels side by side on one page each get their own picture.
    static func map(shownBy rect: CGRect, page: Int, in text: AdventureText, classification: AdventureClassification) -> Int? {
        let shown = Set(text.labels
            .filter { $0.page == page && rect.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
            .compactMap { key(of: $0.text) })
        guard shown.count >= minimumSharedKeys else { return nil }
        var best: (map: Int, shared: Int)?
        for (index, group) in classification.maps.enumerated() {
            let keys = Set(AdventureMapReader.rooms(of: group, in: text).rooms.compactMap { key(of: $0.name) })
            let shared = keys.intersection(shown).count
            if shared >= minimumSharedKeys, shared > best?.shared ?? 0 { best = (index, shared) }
        }
        return best?.map
    }

    /// The key of a room name or a label: its first word without stops ("1. Eingang" is "1", "B12" is
    /// "b12"), when it has a digit and is short.
    static func key(of text: String) -> String? {
        guard let first = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let key = first.trimmingCharacters(in: CharacterSet(charactersIn: ".:)-–")).lowercased()
        return key.contains(where: \.isNumber) && key.count <= 4 ? key : nil
    }

    // MARK: - Use and name

    static func use(ofSection index: Int, classification: AdventureClassification) -> AdventurePictureUse {
        guard let segment = classification.segments.firstIndex(where: { $0.sectionRange.contains(index) && ($0.kind == .character || $0.kind == .map) }) else {
            return .adventure
        }
        let found = classification.segments[segment]
        if found.kind == .map, let map = found.mapIndex { return .map(map: map) }
        if found.kind == .character { return .character(segment: segment) }
        return .adventure
    }

    static func name(
        caption: String?, sectionIndex: Int?, page: Int, use: AdventurePictureUse, text: AdventureText, classification: AdventureClassification
    ) -> String {
        switch use {
        case .character(let segment):
            if let name = classification.segments[segment].name, !name.isEmpty { return name }
        case .map(let map):
            if classification.maps.indices.contains(map), let name = classification.maps[map].name, !name.isEmpty { return name }
        case .adventure:
            break
        }
        if let caption { return shortened(caption) }
        if let sectionIndex, let title = title(forSection: sectionIndex, in: text.sections) { return title }
        return "\(page)"
    }

    /// The title of the section, or of the closest section before it that has one. Headings that
    /// follow each other make one title joined with " – " (a cover, a list of contents): the last
    /// one is the heading of the text.
    static func title(forSection index: Int, in sections: [AdventureTextSection]) -> String? {
        for candidate in stride(from: index, through: 0, by: -1) {
            let parts = sections[candidate].title.components(separatedBy: " – ")
            if let last = parts.last?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty { return shortened(last) }
        }
        return nil
    }

    static func shortened(_ name: String) -> String {
        guard name.count > maximumNameCharacters else { return name }
        let cut = name.prefix(maximumNameCharacters)
        if let space = cut.lastIndex(of: " ") { return String(cut[..<space]) }
        return String(cut)
    }

    /// `names` with the name of the PDF in front and a number behind names that come again:
    /// "Asche der Drachen – Gruft", "Asche der Drachen – Gruft 2".
    static func finalNames(_ names: [String], pdfName: String, levelNames: [String?]? = nil) -> [String] {
        var counts: [String: Int] = [:]
        return names.enumerated().map { index, name in
            counts[name, default: 0] += 1
            let numbered = counts[name]! > 1 ? "\(name) \(counts[name]!)" : name
            // A map that a level name labels is called by it: "Erdgeschoss", "1. Stock", not "Rules – Erdgeschoss".
            if let levelNames, levelNames.indices.contains(index), levelNames[index] != nil { return numbered }
            return pdfName.isEmpty ? numbered : "\(pdfName) – \(numbered)"
        }
    }
}
