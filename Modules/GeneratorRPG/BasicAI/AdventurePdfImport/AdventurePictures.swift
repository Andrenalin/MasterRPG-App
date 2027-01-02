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

    /// The number of pixels; `Int.max` when the file claims more than an `Int` can count.
    var pixelArea: Int {
        let (area, overflow) = pixelWidth.multipliedReportingOverflow(by: pixelHeight)
        return overflow ? .max : area
    }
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
        /// The picture is the stat block itself, drawn as a picture: its text is the Character's values, so there is nothing
        /// more of it to keep as a photo.
        var isStatBlockPicture = false
    }

    /// A stat block that is set as a picture holds its own text: this share of the letters the stat block's section has on the
    /// page lies on the picture, at least this many letters.
    static let minimumStatBlockShare: CGFloat = 0.3
    static let minimumStatBlockLetters = 40

    /// Whether the picture at `rect` is the stat block `segment` itself (its text lies on the picture, as the reading of the
    /// picture's pixels gave it), not a portrait of the creature.
    static func holdsStatBlock(_ rect: CGRect, page: Int, in text: AdventureText, classification: AdventureClassification, segment: Int) -> Bool {
        guard classification.segments.indices.contains(segment) else { return false }
        var inside = 0
        var total = 0
        for index in classification.segments[segment].sectionRange where text.sections.indices.contains(index) {
            for region in text.sections[index].regions where region.page == page && !region.isTitle {
                let letters = region.text.filter(\.isLetter).count
                total += letters
                if rect.contains(CGPoint(x: region.bounds.midX, y: region.bounds.midY)) { inside += letters }
            }
        }
        return inside >= minimumStatBlockLetters && CGFloat(inside) >= CGFloat(total) * minimumStatBlockShare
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
        var placement = Placement(sectionIndex: sectionIndex, caption: caption, name: name, use: use)
        if case .character(let segment) = use {
            placement.isStatBlockPicture = holdsStatBlock(rect, page: page, in: text, classification: classification, segment: segment)
        }
        return placement
    }

    // MARK: - Level by its label

    /// The picture is the map of a level when the label of that level stands on it and covers most of it: a picture
    /// that holds the name of a level and little else.
    static let minimumLabelledShare: CGFloat = 0.8

    /// The level that a label of `text` names on the picture at `rect`, the first one in reading order; a label that is only
    /// the level name wins over one that has the numbers of the map in it ("EBENE 2" over "11 11 EBENE 3 12").
    static func level(labelling rect: CGRect, page: Int, in text: AdventureText) -> AdventureLevelName.Level? {
        var first: AdventureLevelName.Level?
        for label in text.labels where label.page == page && shares(label.picture, rect) {
            guard let level = AdventureLevelName.label(from: label.text) else { continue }
            if AdventureLevelName.isClean(label.text) { return level }
            first = first ?? level
        }
        return first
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
        let labels = labels(on: rect, page: page, in: text)
        let shown = Set(labels.compactMap { key(of: $0.text) })
        guard shown.count >= minimumSharedKeys else { return nil }
        let shownTexts = Set(labels.map { AdventureStatBlockRules.fold($0.text) })
        var best: (map: Int, shared: Int, names: Int, distance: Int)?
        for (index, group) in classification.maps.enumerated() {
            let rooms = AdventureMapReader.rooms(of: group, in: text).rooms
            let shared = Set(rooms.compactMap { key(of: $0.name) }).intersection(shown).count
            guard shared >= minimumSharedKeys else { continue }
            // The rooms of two levels are both numbered from 1 and share as many keys with the picture. Then the level whose
            // rooms the picture names ("2 Konsultation") is its, and then the one whose text is closest to the picture's page.
            let names = rooms.filter { shownTexts.contains(AdventureStatBlockRules.fold($0.name)) }.count
            let distance = group.sectionIndices.compactMap { section -> Int? in
                guard text.sections.indices.contains(section) else { return nil }
                let pages = text.sections[section].firstPage...max(text.sections[section].firstPage, text.sections[section].lastPage)
                return pages.contains(page) ? 0 : min(abs(page - pages.lowerBound), abs(page - pages.upperBound))
            }.min() ?? Int.max
            if let current = best, (shared, names, -distance) <= (current.shared, current.names, -current.distance) { continue }
            best = (index, shared, names, distance)
        }
        return best?.map
    }

    /// The labels that stand on the picture at `rect`.
    static func labels(on rect: CGRect, page: Int, in text: AdventureText) -> [AdventurePictureLabel] {
        text.labels.filter { $0.page == page && rect.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
    }

    /// A level whose room numbers no picture shows (Vision misses the numbers set in large outlined type) goes with the map
    /// picture that shows at least this many of them and the most.
    static let minimumKeysToClaim = 2
    /// A level has at least this many rooms to be claimed so.
    static let minimumRoomsToClaim = 3
    /// A map with this many times the pixels of every other map of the same pages is the map of their level.
    static let minimumMapDominance = 3

    /// `pictures` where every level whose rooms the labels do not place (`map(shownBy:)` needs `minimumSharedKeys` of them) goes
    /// with the map picture that shows most of its room numbers, when at least `minimumKeysToClaim`. The text near a picture
    /// had put the level with the wrong one: the drawing of a trap in room 9 sat in the text of the level, the map of the
    /// whole dungeon beside the "Hintergrund" did not. The pictures that were put with the level by the text alone, and that
    /// show none of its numbers, become illustrations of the Adventure: a drawing of one room is no map of the level.
    static func claimingLevels(_ pictures: [AdventurePicture], in text: AdventureText, classification: AdventureClassification) -> [AdventurePicture] {
        var result = pictures
        for (index, group) in classification.maps.enumerated() {
            let rooms = AdventureMapReader.rooms(of: group, in: text).rooms
            guard rooms.count >= minimumRoomsToClaim else { continue }
            let keys = Set(rooms.compactMap { key(of: $0.name) })
            func shared(_ picture: AdventurePicture) -> Int {
                guard let rect = picture.bounds else { return 0 }
                return Set(labels(on: rect, page: picture.page, in: text).compactMap { key(of: $0.text) }).intersection(keys).count
            }
            let members = result.indices.filter { result[$0].use == .map(map: index) }
            if members.contains(where: { shared(result[$0]) >= minimumSharedKeys }) { continue }
            // The maps of another level, or with a level name of their own, are not this level's.
            let candidates = result.indices.filter { position in
                guard result[position].levelName == nil, case .map(let map) = result[position].use else { return false }
                return map == index || map >= classification.maps.count
            }
            var chosen = candidates.map { ($0, shared(result[$0]), result[$0].pixelArea) }
                .filter { $0.1 >= minimumKeysToClaim }
                .max { ($0.1, $0.2) < ($1.1, $1.2) }?.0
            // A level that no picture is put with, and that the numbers do not place: the one map the model found on the pages of
            // its text is its map, when it is the only one ("Hauptdeck" over three pages, its deck plan in the middle).
            if chosen == nil, members.isEmpty {
                // From its first to its last page: a page that is all map belongs to no section.
                let sections = group.sectionIndices.filter(text.sections.indices.contains).map { text.sections[$0] }
                let first = sections.map(\.firstPage).min() ?? 0
                let pages = first...max(first, sections.map(\.lastPage).max() ?? first)
                let onItsPages = candidates.filter { position in
                    if case .map(let map) = result[position].use, map >= classification.maps.count { return pages.contains(result[position].page) }
                    return false
                }
                // The only one, or one far larger than the others (the dungeon beside a sketch of its entrance).
                let bySize = onItsPages.sorted { result[$0].pixelArea > result[$1].pixelArea }
                if let largest = bySize.first, bySize.count == 1 || result[largest].pixelArea / minimumMapDominance >= result[bySize[1]].pixelArea {
                    chosen = largest
                }
            }
            guard let chosen else { continue }
            for member in members where member != chosen {
                result[member].use = .adventure
                result[member].name = name(
                    caption: result[member].caption, sectionIndex: result[member].sectionIndex, page: result[member].page,
                    use: .adventure, text: text, classification: classification
                )
            }
            result[chosen].use = .map(map: index)
            result[chosen].name = name(
                caption: result[chosen].caption, sectionIndex: result[chosen].sectionIndex, page: result[chosen].page,
                use: .map(map: index), text: text, classification: classification
            )
            // A level that its text titles ("Die Seeteufel – Hauptdeck") is called so, without the name of the PDF in front.
            let claimedName = result[chosen].name
            if AdventureLevelName.label(from: claimedName.components(separatedBy: " – ").last ?? claimedName) != nil {
                result[chosen].levelName = claimedName
            }
        }
        return result
    }

    /// `pictures` named for what they are now that the model has said what each shows: a map the model found is named as a map
    /// (no line of a blurb for a name), and a picture that is no map any more but was named as the map of a level nothing names
    /// (the model saw an illustration) is named by its caption or its section again. A picture that a level name labels keeps its name.
    static func namingByUse(_ pictures: [AdventurePicture], in text: AdventureText, classification: AdventureClassification) -> [AdventurePicture] {
        pictures.map { picture in
            guard picture.levelName == nil else { return picture }
            if case .map = picture.use {} else if !picture.name.isEmpty { return picture }
            var named = picture
            named.name = name(
                caption: picture.caption, sectionIndex: picture.sectionIndex, page: picture.page, use: picture.use,
                text: text, classification: classification
            )
            return named
        }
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
            if classification.maps.indices.contains(map) {
                if let name = classification.maps[map].name, !name.isEmpty { return name }
                // The rooms of a level that nothing names: the text next to the picture ("Hintergrund", a room) is no name of it.
                return caption.map(shortened) ?? ""
            }
        case .adventure:
            break
        }
        if let caption { return shortened(caption) }
        if let sectionIndex, let title = title(forSection: sectionIndex, in: text.sections) {
            // A line of the blurb on a cover ("EINE FINSTERE MACHT, DIE SICH NACH RACHE SEHNT …") is no name of a map.
            if case .map = use, isSentence(title) { return "" }
            return title
        }
        return "\(page)"
    }

    /// A title with a trailing ellipsis or more than `maximumTitleWords` words reads as a sentence ("D4, D5, D6 Unterwasserhöhlen" is
    /// a name, a comma does not make it a sentence).
    static func isSentence(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.hasSuffix("..") || trimmed.hasSuffix("…") || trimmed.split(whereSeparator: \.isWhitespace).count > maximumTitleWords
    }

    static let maximumTitleWords = 6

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
            // A picture without a name of its own (the map of a level that nothing in the book names) is called by the PDF.
            if name.isEmpty { return counts[name]! > 1 ? "\(pdfName) \(counts[name]!)" : pdfName }
            let numbered = counts[name]! > 1 ? "\(name) \(counts[name]!)" : name
            // A map that a level name labels is called by it: "Erdgeschoss", "1. Stock", not "Rules – Erdgeschoss".
            if let levelNames, levelNames.indices.contains(index), levelNames[index] != nil { return numbered }
            return pdfName.isEmpty ? numbered : "\(pdfName) – \(numbered)"
        }
    }
}
