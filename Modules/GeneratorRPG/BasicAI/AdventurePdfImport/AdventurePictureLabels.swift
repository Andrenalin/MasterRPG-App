// @copyright André Trettin

import CoreGraphics
import Foundation

/// Text that stands on a picture of an adventure: the numbers of the rooms on a map, the name of a
/// level ("EBENE 1"), the name of a place on a map of the region, a logo. It is no text of the
/// adventure but belongs to its picture: the map reader names a map with it and puts the rooms of
/// the key with the picture whose numbers they have.
public struct AdventurePictureLabel: Sendable, Equatable {
    public internal(set) var text: String
    /// 1-based.
    public internal(set) var page: Int
    /// Where the label stands, in PDF coordinates (the origin is at the bottom left).
    public internal(set) var bounds: CGRect
    /// The picture it stands on.
    public internal(set) var picture: CGRect
}

/// Takes the text that stands on a picture out of the text of the page.
///
/// Only sparse text is a label: a few short lines on a picture much larger than they are. A picture
/// that holds paragraphs (a box of text with a picture behind it, a stat block drawn as a picture) is
/// content, and so is a picture as large as most of the page (a background).
enum AdventurePictureLabels {
    /// `layout` with the lines that are labels of its pictures (`images`) moved to `labels`.
    static func separated(_ layout: AdventurePageLayout) -> AdventurePageLayout {
        var result = layout
        let pageArea: CGFloat = layout.size.width * layout.size.height
        let pictures: [CGRect] = layout.images
            .filter { picture in
                let share: CGFloat = area(of: picture) / max(pageArea, 1)
                return share >= minimumPictureShare && share <= maximumPictureShare
            }
            .sorted { area(of: $0) > area(of: $1) }
        let body = bodyHeight(of: layout)
        var taken = Set<Int>()
        var labels: [(index: Int, picture: CGRect)] = []
        for picture in pictures {
            let onIt = layout.lines.indices.filter { !taken.contains($0) && isOn(layout.lines[$0], picture) }
            // A picture with a title on it is the title set as a picture (the cover's lettering): all its lines are text.
            guard !onIt.contains(where: { isTitle(layout.lines[$0], bodyHeight: body) }) else { continue }
            guard !onIt.isEmpty, isSparse(onIt.map { layout.lines[$0] }, on: picture, bodyHeight: body) else { continue }
            for index in onIt {
                taken.insert(index)
                labels.append((index, picture))
            }
        }
        guard !labels.isEmpty else { return layout }
        result.lines = layout.lines.indices.filter { !taken.contains($0) }.map { layout.lines[$0] }
        result.labels += labels.sorted { $0.index < $1.index }.map { label in
            let line = layout.lines[label.index]
            return AdventurePictureLabel(text: line.text, page: layout.number, bounds: line.bounds, picture: label.picture)
        }
        return result
    }

    /// A line in the type of a heading (bold, at least `titleHeightFactor` times the body height) of two words or more that names no
    /// level is a title set as a picture ("DER VERLASSENE MAGIERTURM" over the cover), not a label of it. A level name ("ERDGESCHOSS")
    /// on a map is one.
    static func isTitle(_ line: AdventureLayoutLine, bodyHeight: CGFloat) -> Bool {
        guard line.isBold, bodyHeight > 0, line.bounds.height >= bodyHeight * titleHeightFactor,
              line.text.split(separator: " ").count >= minimumTitleWords else { return false }
        return AdventureLevelName.label(from: line.text) == nil
    }

    static let titleHeightFactor: CGFloat = 1.5
    static let minimumTitleWords = 2

    /// A picture smaller than this share of the page is an icon or an ornament: what stands on it is text.
    static let minimumPictureShare: CGFloat = 0.015
    /// A picture larger than this share of the page is a background.
    static let maximumPictureShare: CGFloat = 0.7
    /// A label has at most this many words (labels next to each other are read as one line: "zu 7 3 zu 7").
    static let maximumLabelWords = 5
    /// The labels of a picture cover at most this share of it. More small lines are the values of a
    /// stat block drawn as a picture.
    static let maximumTextShare: CGFloat = 0.2
    /// Labels in large type (at least `largeTypeFactor` times the page's body lines: a map lettered in
    /// large type) may cover this share.
    static let maximumLargeTextShare: CGFloat = 0.35
    static let largeTypeFactor: CGFloat = 1.8
    /// A picture with this many lines of field names ("KÖR:") holds a stat block, no labels.
    static let minimumFieldLines = 3

    private static func area(of rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }

    private static func isOn(_ line: AdventureLayoutLine, _ picture: CGRect) -> Bool {
        picture.insetBy(dx: -1, dy: -1).contains(CGPoint(x: line.bounds.midX, y: line.bounds.midY))
    }

    /// Short lines that cover little of the picture, or a few words in all however large (a logo,
    /// "DUNGEON 2GO").
    private static func isSparse(_ lines: [AdventureLayoutLine], on picture: CGRect, bodyHeight: CGFloat) -> Bool {
        let wordCounts = lines.map { $0.text.split(separator: " ").count }
        guard wordCounts.allSatisfy({ $0 <= maximumLabelWords }) else { return false }
        // Field names with a colon ("KÖR:", "AGI: 8", Vision's "BE; 0"): a stat block or a form, no map.
        let fields = lines.filter { $0.text.contains(#/\p{L}{2,}\s?[:;]/#) }.count
        if fields >= minimumFieldLines { return false }
        if wordCounts.reduce(0, +) <= maximumLabelWords { return true }
        let text: CGFloat = lines.reduce(0) { $0 + area(of: $1.bounds) }
        let heights = lines.map(\.bounds.height).sorted()
        let isLarge = bodyHeight > 0 && heights[heights.count / 2] >= bodyHeight * largeTypeFactor
        return text <= area(of: picture) * (isLarge ? maximumLargeTextShare : maximumTextShare)
    }

    /// The median height of the page's lines.
    private static func bodyHeight(of layout: AdventurePageLayout) -> CGFloat {
        let heights = layout.lines.map(\.bounds.height).sorted()
        return heights.isEmpty ? 0 : heights[heights.count / 2]
    }
}
