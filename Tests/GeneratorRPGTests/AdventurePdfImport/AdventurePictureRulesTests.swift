// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// Which images are pictures, which section they sit in, what they are called.
@Suite("Adventure PDF pictures")
struct AdventurePictureRulesTests {
    static let page = AdventureImageSelection.Page(size: CGSize(width: 595, height: 842), blockCount: 10)

    static let report = AdventureTextReport(
        pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )

    static func slot(
        _ index: Int, page: Int = 1, x: CGFloat = 50, y: CGFloat = 400, width: CGFloat = 200, height: CGFloat = 150,
        pixels: Int = 600, identity: UInt? = nil
    ) -> AdventureImageSelection.Slot {
        AdventureImageSelection.Slot(
            index: index, page: page, rect: CGRect(x: x, y: y, width: width, height: height),
            pixelWidth: pixels, pixelHeight: pixels * 3 / 4, identity: identity ?? UInt(index)
        )
    }

    static func select(_ slots: [AdventureImageSelection.Slot], pages: Int = 5) -> [Int] {
        AdventureImageSelection.select(slots, pages: Dictionary(uniqueKeysWithValues: (1...pages).map { ($0, page) })).map(\.index)
    }

    // MARK: - Selection

    @Test("A picture with content is taken")
    func takesPicture() {
        #expect(Self.select([Self.slot(0)]) == [0])
    }

    @Test("Icons, slices and banners are not pictures")
    func leavesOutSmallAndThin() {
        #expect(Self.select([Self.slot(0, pixels: 100)]).isEmpty)
        #expect(Self.select([Self.slot(0, width: 30, height: 30)]).isEmpty)
        #expect(Self.select([Self.slot(0, width: 500, height: 40)]).isEmpty)
    }

    @Test("What is drawn on the page background is not a picture")
    func leavesOutBackground() {
        let background = Self.slot(0, x: 0, y: 0, width: 595, height: 842, pixels: 900)
        #expect(Self.select([background]).isEmpty)
        // A full-page picture of a page with hardly any text is a picture.
        let sparse = AdventureImageSelection.Page(size: Self.page.size, blockCount: 1)
        #expect(AdventureImageSelection.select([background], pages: [1: sparse]).map(\.index) == [0])
    }

    @Test("An image that comes on three pages is part of the layout")
    func leavesOutRepeated() {
        let logos = (1...3).map { Self.slot($0, page: $0, identity: 99) }
        #expect(Self.select(logos + [Self.slot(10, page: 1, identity: 5)]) == [10])
        // On two pages it is a picture, taken once.
        let twice = (1...2).map { Self.slot($0, page: $0, identity: 99) }
        #expect(Self.select(twice) == [1])
    }

    @Test("An image that comes three times on one page is a pattern")
    func leavesOutPattern() {
        let tiles = (0..<3).map { Self.slot($0, x: CGFloat($0) * 210, identity: 7) }
        #expect(Self.select(tiles).isEmpty)
    }

    @Test("A small image on a larger one is a detail of it")
    func leavesOutDetail() {
        let map = Self.slot(0, x: 50, y: 300, width: 400, height: 400, pixels: 900)
        let compass = Self.slot(1, x: 380, y: 320, width: 60, height: 60, pixels: 200)
        #expect(Self.select([map, compass]) == [0])
    }

    @Test("The pictures come in reading order")
    func order() {
        let pictures = [Self.slot(0, page: 2), Self.slot(1, page: 1, y: 100), Self.slot(2, page: 1, y: 500)]
        #expect(Self.select(pictures) == [2, 1, 0])
    }

    // MARK: - Section, caption, name

    static func region(_ text: String, page: Int = 1, x: CGFloat = 50, y: CGFloat, width: CGFloat = 200, height: CGFloat = 12, isTitle: Bool = false) -> AdventureTextRegion {
        AdventureTextRegion(page: page, bounds: CGRect(x: x, y: y, width: width, height: height), text: text, isTitle: isTitle)
    }

    static func section(_ title: String, page: Int = 1, regions: [AdventureTextRegion]) -> AdventureTextSection {
        AdventureTextSection(title: title, content: regions.map(\.text).joined(separator: "\n\n"), firstPage: page, lastPage: page, regions: regions)
    }

    static let sections = [
        section("Der Hof", regions: [region("Der Hof", y: 780, isTitle: true), region("Ein langer Text über den Hof und seine Bewohner.", y: 740)]),
        section("Die Gruft", regions: [region("Die Gruft", y: 300, isTitle: true), region("Hier liegt der Schatz begraben.", y: 260)])
    ]

    @Test("A picture belongs to the section with the closest text")
    func sectionOfPicture() {
        #expect(AdventurePictureAssignment.section(of: CGRect(x: 50, y: 600, width: 200, height: 120), page: 1, in: Self.sections) == 0)
        #expect(AdventurePictureAssignment.section(of: CGRect(x: 50, y: 330, width: 200, height: 120), page: 1, in: Self.sections) == 1)
    }

    @Test("A picture on a page without text belongs to the section that covers the page")
    func sectionOfTextlessPage() {
        let sections = [Self.section("Anfang", page: 1, regions: []), AdventureTextSection(title: "Ende", content: "", firstPage: 3, lastPage: 4)]
        #expect(AdventurePictureAssignment.section(of: CGRect(x: 0, y: 0, width: 100, height: 100), page: 2, in: sections) == 0)
        #expect(AdventurePictureAssignment.section(of: CGRect(x: 0, y: 0, width: 100, height: 100), page: 4, in: sections) == 1)
        #expect(AdventurePictureAssignment.section(of: CGRect(x: 0, y: 0, width: 100, height: 100), page: 1, in: []) == nil)
    }

    @Test("A short line under the picture is its caption")
    func captionBelow() {
        let picture = CGRect(x: 50, y: 400, width: 200, height: 150)
        let sections = [Self.section("Der Hof", regions: [Self.region("Der Hof im Nebel", y: 380), Self.region("Ein langer Text, der kein Bildtext ist und viel zu viele Wörter hat, um einer zu sein.", y: 360)])]
        #expect(AdventurePictureAssignment.caption(for: picture, page: 1, in: sections) == "Der Hof im Nebel")
    }

    @Test("Stat labels, numbers, credits and far lines are no captions")
    func notCaptions() {
        let picture = CGRect(x: 50, y: 400, width: 200, height: 150)
        for text in ["GH: 3 GK: gr EP: 92", "Erfahrungspunkte:", "53", "FHD", "(c) William McAusland, used with permission", "Das ist ein ganzer Satz. Und noch einer."] {
            let sections = [Self.section("T", regions: [Self.region(text, y: 380)])]
            #expect(AdventurePictureAssignment.caption(for: picture, page: 1, in: sections) == nil, "\(text)")
        }
        let far = [Self.section("T", regions: [Self.region("Der Hof im Nebel", y: 200)])]
        #expect(AdventurePictureAssignment.caption(for: picture, page: 1, in: far) == nil)
        // A title below the picture is the title of the next section.
        let title = [Self.section("T", regions: [Self.region("Der Hof im Nebel", y: 380, isTitle: true)])]
        #expect(AdventurePictureAssignment.caption(for: picture, page: 1, in: title) == nil)
        // Text on the picture is a label.
        let label = [Self.section("T", regions: [Self.region("Sandors Gruft", y: 450)])]
        #expect(AdventurePictureAssignment.caption(for: picture, page: 1, in: label) == nil)
    }

    @Test("The name is the caption, else the last heading of the section, else the page")
    func names() {
        let text = AdventureText(sections: [Self.section("Titel – Kapitel Eins", regions: [])], report: Self.report)
        let classification = AdventureClassification(segments: [], maps: [])
        #expect(AdventurePictureAssignment.name(caption: "Der Hof", sectionIndex: 0, page: 3, use: .adventure, text: text, classification: classification) == "Der Hof")
        #expect(AdventurePictureAssignment.name(caption: nil, sectionIndex: 0, page: 3, use: .adventure, text: text, classification: classification) == "Kapitel Eins")
        #expect(AdventurePictureAssignment.name(caption: nil, sectionIndex: nil, page: 3, use: .adventure, text: text, classification: classification) == "3")
    }

    @Test("Two maps side by side are told apart by the room numbers on them")
    func mapByLabels() {
        let sections = [
            Self.section("Ebene 1", regions: []),
            Self.section("1 - Eingang", regions: []), Self.section("2 - Halle", regions: []), Self.section("3 - Gruft", regions: []),
            Self.section("Ebene 2", regions: []),
            Self.section("16 - Turm", regions: []), Self.section("17 - Zinne", regions: []), Self.section("18 - Hort", regions: [])
        ]
        let left = CGRect(x: 45, y: 610, width: 249, height: 187)
        let right = CGRect(x: 300, y: 609, width: 249, height: 187)
        let labels = [("1", left), ("2", left), ("3", left), ("16", right), ("17", right), ("18", right), ("Ebene", right)].map { text, picture in
            AdventurePictureLabel(text: text, page: 2, bounds: CGRect(x: picture.midX, y: picture.midY, width: 8, height: 10), picture: picture)
        }
        let text = AdventureText(sections: sections, report: Self.report, labels: labels)
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: "Ebene 1", sectionIndices: [0, 1, 2, 3], evidence: []),
            AdventureMapGroup(name: "Ebene 2", sectionIndices: [4, 5, 6, 7], evidence: [])
        ])

        #expect(AdventurePictureAssignment.map(shownBy: left, page: 2, in: text, classification: classification) == 0)
        #expect(AdventurePictureAssignment.map(shownBy: right, page: 2, in: text, classification: classification) == 1)
        #expect(AdventurePictureAssignment.map(shownBy: right, page: 3, in: text, classification: classification) == nil)
        #expect(AdventurePictureAssignment.key(of: "1. Eingang") == "1")
        #expect(AdventurePictureAssignment.key(of: "Ebene 1") == nil)
    }

    @Test("A title that is empty gives way to the closest one before it")
    func nameOfUntitledSection() {
        let sections = [Self.section("Der Hof", regions: []), Self.section("", regions: [])]
        #expect(AdventurePictureAssignment.title(forSection: 1, in: sections) == "Der Hof")
    }

    @Test("A long name is cut at a word")
    func shortening() {
        let long = Array(repeating: "Wort", count: 30).joined(separator: " ")
        let name = AdventurePictureAssignment.shortened(long)
        #expect(name.count <= AdventurePictureAssignment.maximumNameCharacters)
        #expect(!name.hasSuffix(" "))
    }

    @Test("The name of the PDF is put in front, a number behind a name that comes again")
    func finalNames() {
        #expect(AdventurePictureAssignment.finalNames(["Gruft", "Hof", "Gruft", "Gruft"], pdfName: "Asche")
            == ["Asche – Gruft", "Asche – Hof", "Asche – Gruft 2", "Asche – Gruft 3"])
        #expect(AdventurePictureAssignment.finalNames(["Gruft"], pdfName: "") == ["Gruft"])
    }
}
