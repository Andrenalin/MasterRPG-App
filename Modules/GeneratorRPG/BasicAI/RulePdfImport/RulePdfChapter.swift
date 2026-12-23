// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// The chapters "New Rule from PDF" makes a Rule of.
public enum RulePdfChapterKind: String, CaseIterable, Sendable {
    case creation
    case levelUp

    /// The tag of the Rule. The Character generator finds its rules by it, so it is the same in every language.
    public var tag: String {
        switch self {
        case .creation: "character-creation"
        case .levelUp: "level-up"
        }
    }
}

/// One entry of the outline (the bookmarks) of a PDF.
public struct RulePdfOutlineEntry: Sendable, Equatable {
    public var title: String
    /// 1-based.
    public var page: Int
    /// 0 for the top level.
    public var level: Int

    public init(title: String, page: Int, level: Int) {
        self.title = title
        self.page = page
        self.level = level
    }
}

/// A place of a paragraph on a page, in PDF coordinates (the origin is at the bottom left).
public struct RulePdfPlace: Sendable, Equatable {
    public var page: Int
    public var bounds: CGRect

    public init(page: Int, bounds: CGRect) {
        self.page = page
        self.bounds = bounds
    }
}

/// A title or a paragraph of a chapter, with where it stands. More than one place when a column or a page cut it.
public struct RulePdfParagraph: Sendable, Equatable {
    public var text: String
    public var isTitle: Bool
    public var places: [RulePdfPlace]

    public init(text: String, isTitle: Bool = false, places: [RulePdfPlace]) {
        self.text = text
        self.isTitle = isTitle
        self.places = places
    }

    public var page: Int { places.first?.page ?? 1 }
}

/// A chapter of the book: its title and its text, in reading order.
public struct RulePdfChapter: Sendable, Equatable {
    public var kind: RulePdfChapterKind
    public var title: String
    public var paragraphs: [RulePdfParagraph]
    /// The chapter was longer than what is read of it.
    public var isCut: Bool

    public init(kind: RulePdfChapterKind, title: String, paragraphs: [RulePdfParagraph], isCut: Bool = false) {
        self.kind = kind
        self.title = title
        self.paragraphs = paragraphs
        self.isCut = isCut
    }

    public var firstPage: Int { paragraphs.map(\.page).min() ?? 1 }
    public var lastPage: Int { paragraphs.flatMap(\.places).map(\.page).max() ?? firstPage }
}

#endif
