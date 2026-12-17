// @copyright André Trettin

import CoreGraphics
import Foundation

/// Decides which of the images a PDF draws are pictures of the adventure (a map, a portrait, an
/// illustration, a handout) and which are the dressing of the layout (a frame, a logo on every
/// page, the parchment under the text, the slices a page decoration is cut into).
///
/// Pure: it only looks at where and how large each image is.
enum AdventureImageSelection {
    /// An image drawn on a page.
    struct Slot: Sendable, Equatable {
        /// Tells the caller which image it is.
        var index: Int
        var page: Int
        var rect: CGRect
        var pixelWidth: Int
        var pixelHeight: Int
        /// The same for the same image object, whatever page draws it.
        var identity: UInt

        /// The number of pixels; `Int.max` when the file claims more than an `Int` can count.
        var pixelArea: Int {
            let (area, overflow) = pixelWidth.multipliedReportingOverflow(by: pixelHeight)
            return overflow ? .max : area
        }
    }

    struct Page: Sendable, Equatable {
        var size: CGSize
        /// How many blocks of text (paragraphs and titles) the page has.
        var blockCount: Int
    }

    /// Least pixels of the shorter side: smaller images are icons, bullets and slices.
    static let minimumPixelSide = 120
    /// Least size on the page, in points (an inch is 72).
    static let minimumPointSide: CGFloat = 48
    /// Longest side over shortest side on the page at most: rules and banners are more elongated.
    static let maximumAspect: CGFloat = 6
    /// An image that is drawn on this many pages, or this many times on one page, is part of the layout.
    static let repeatCount = 3
    /// An image that covers this share of the page and lies under this many blocks of text is the
    /// background. A page that is only a picture has no text.
    static let backgroundCoverage: CGFloat = 0.8
    static let backgroundBlockCount = 3
    /// An image inside a larger one and smaller than this share of it is something drawn on it (a
    /// compass on a map).
    static let containedShare: CGFloat = 0.35
    static let containmentTolerance: CGFloat = 4

    /// The slots that are pictures, in reading order of the pages. An image that is drawn more than
    /// once (on two pages) is picked once, at its first place.
    static func select(_ slots: [Slot], pages: [Int: Page]) -> [Slot] {
        let sized = slots.filter { isLargeEnough($0) }

        var pagesOfImage: [UInt: Set<Int>] = [:]
        var timesOnPage: [UInt: [Int: Int]] = [:]
        for slot in sized {
            pagesOfImage[slot.identity, default: []].insert(slot.page)
            timesOnPage[slot.identity, default: [:]][slot.page, default: 0] += 1
        }
        var seen: Set<UInt> = []
        var candidates: [Slot] = []
        for slot in sized.sorted(by: { ($0.page, -$0.rect.maxY, $0.rect.minX) < ($1.page, -$1.rect.maxY, $1.rect.minX) }) {
            if (pagesOfImage[slot.identity]?.count ?? 0) >= repeatCount { continue }
            if (timesOnPage[slot.identity]?.values.max() ?? 0) >= repeatCount { continue }
            if isBackground(slot, page: pages[slot.page]) { continue }
            guard seen.insert(slot.identity).inserted else { continue }
            candidates.append(slot)
        }
        return candidates.filter { slot in
            !candidates.contains { other in other.index != slot.index && other.page == slot.page && isDrawnOn(slot, over: other) }
        }
    }

    static func isLargeEnough(_ slot: Slot) -> Bool {
        let shortSide = min(slot.rect.width, slot.rect.height)
        guard min(slot.pixelWidth, slot.pixelHeight) >= minimumPixelSide, shortSide >= minimumPointSide else { return false }
        return max(slot.rect.width, slot.rect.height) / shortSide <= maximumAspect
    }

    static func isBackground(_ slot: Slot, page: Page?) -> Bool {
        guard let page, page.size.width > 0, page.size.height > 0 else { return false }
        let covered = slot.rect.intersection(CGRect(origin: .zero, size: page.size))
        guard !covered.isNull else { return false }
        return covered.width * covered.height >= backgroundCoverage * page.size.width * page.size.height && page.blockCount >= backgroundBlockCount
    }

    static func isDrawnOn(_ slot: Slot, over other: Slot) -> Bool {
        let outer = other.rect.insetBy(dx: -containmentTolerance, dy: -containmentTolerance)
        return outer.contains(slot.rect)
            && slot.rect.width * slot.rect.height < containedShare * other.rect.width * other.rect.height
    }
}
