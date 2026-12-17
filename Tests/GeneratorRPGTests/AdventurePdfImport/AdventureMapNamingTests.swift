// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The name of a map: the level name on it, the title printed on it, the heading of its level in the text.
@Suite("Names of the maps of a PDF")
struct AdventureMapNamingTests {
    private static let report = AdventureTextReport(
        pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )

    private func region(_ text: String, page: Int = 1, in bounds: CGRect = .zero, isTitle: Bool = false) -> AdventureTextRegion {
        AdventureTextRegion(page: page, bounds: bounds, text: text, isTitle: isTitle)
    }

    private func section(_ title: String, page: Int = 1, regions: [AdventureTextRegion] = []) -> AdventureTextSection {
        AdventureTextSection(title: title, content: "Text", firstPage: page, lastPage: page, regions: regions)
    }

    private func text(_ sections: [AdventureTextSection], labels: [AdventurePictureLabel] = []) -> AdventureText {
        AdventureText(sections: sections, report: Self.report, labels: labels)
    }

    private func map(_ page: Int, at rect: CGRect, group: Int = 9, levelName: String? = nil) -> AdventurePicture {
        AdventurePicture(
            page: page, name: "Old", use: .map(map: group), pixelWidth: 400, pixelHeight: 400, data: Data([1]), bounds: rect, levelName: levelName
        )
    }

    private let rect = CGRect(x: 30, y: 50, width: 380, height: 510)

    // MARK: - Level label

    @Test("A label that is only the level name wins over one with the numbers of the map around it")
    func cleanLabelWins() {
        let picture = CGRect(x: 217, y: 342, width: 335, height: 456)
        func label(_ text: String) -> AdventurePictureLabel {
            AdventurePictureLabel(text: text, page: 3, bounds: CGRect(x: 300, y: 500, width: 40, height: 10), picture: picture)
        }
        let adventure = text([section("Der Keller")], labels: [label("11 11"), label("11 11 EBENE 3 12"), label("EBENE 2")])
        #expect(AdventurePictureAssignment.level(labelling: picture, page: 3, in: adventure)?.name == "Ebene 2")
        let garbled = text([section("Der Keller")], labels: [label("11 11 EBENE 3 12")])
        #expect(AdventurePictureAssignment.level(labelling: picture, page: 3, in: garbled) != nil)
        #expect(AdventureLevelName.isClean("1. STOCK"))
        #expect(!AdventureLevelName.isClean("11 11 EBENE 3 12"))
    }

    // MARK: - Printed title

    @Test("The largest horizontal text on the picture is its title; room labels, legends and rotated text are not")
    func printedTitle() {
        func label(_ text: String, _ bounds: CGRect) -> AdventurePictureLabel {
            AdventurePictureLabel(text: text, page: 23, bounds: bounds, picture: rect)
        }
        let adventure = text([section("Kohlesenke")], labels: [
            label("4 Essbereich/Küche", CGRect(x: 100, y: 200, width: 90, height: 11)),
            label("Zisterne", CGRect(x: 100, y: 300, width: 40, height: 12)),
            label("Pfad der Tausend Lichter", CGRect(x: 200, y: 300, width: 80, height: 90)),
            label("Zwergenviertel Kohlesenke", CGRect(x: 171, y: 520, width: 237, height: 25))
        ])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 23, in: adventure) == "Zwergenviertel Kohlesenke")
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 24, in: adventure) == nil)
    }

    @Test("A title of the text that lies within the picture is its title; one beside it is not")
    func titleRegionOnPicture() {
        let inside = region("Zwergenfestung", page: 32, in: CGRect(x: 304, y: 530, width: 94, height: 18), isTitle: true)
        let beside = region("Eingang Süd", page: 32, in: CGRect(x: 500, y: 530, width: 94, height: 18), isTitle: true)
        let adventure = text([section("Eingang", page: 32, regions: [inside, beside])])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 32, in: adventure) == "Zwergenfestung")
    }

    @Test("A map with a printed title is named by it, without the name of the PDF")
    func appliesTitle() {
        let label = AdventurePictureLabel(text: "Übersichtskarte Barcamar", page: 11, bounds: CGRect(x: 60, y: 520, width: 300, height: 30), picture: rect)
        let adventure = text([section("Die Zwergenhallen")], labels: [label])
        let classification = AdventureClassification(segments: [], maps: [])
        let result = AdventureMapNaming.apply(to: [map(11, at: rect)], text: adventure, classification: classification)
        #expect(result[0].name == "Übersichtskarte Barcamar")
        #expect(result[0].levelName == "Übersichtskarte Barcamar")
        let names = AdventurePdfPictures.named(result, pdfName: "Halle von Barcamar").map(\.name)
        #expect(names == ["Übersichtskarte Barcamar"])
    }

    @Test("Names of places that are all alike are no title")
    func placeNamesAreNoTitle() {
        func label(_ text: String, _ y: CGFloat) -> AdventurePictureLabel {
            AdventurePictureLabel(text: text, page: 1, bounds: CGRect(x: 100, y: y, width: 60, height: 12), picture: rect)
        }
        let adventure = text([section("Friedhof")], labels: [label("Bauer Hurd", 200), label("Sandors", 300), label("Grutz", 400)])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 1, in: adventure) == nil)
        // A lone label is compared with nothing.
        let lone = text([section("Friedhof")], labels: [AdventurePictureLabel(text: "Friedhof von Crimlak", page: 1, bounds: CGRect(x: 100, y: 400, width: 200, height: 20), picture: rect)])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 1, in: lone) == "Friedhof von Crimlak")
    }

    @Test("A title set in two lines is one title; a number under a title is not part of it")
    func stackedTitle() {
        func label(_ text: String, _ bounds: CGRect) -> AdventurePictureLabel {
            AdventurePictureLabel(text: text, page: 1, bounds: bounds, picture: rect)
        }
        let adventure = text([section("Friedhof")], labels: [
            label("Bauer Hurd", CGRect(x: 100, y: 500, width: 37, height: 6)),
            label("Sandors", CGRect(x: 100, y: 480, width: 28, height: 6)),
            label("Friedhof", CGRect(x: 111, y: 144, width: 62, height: 13)),
            label("von Crimlak", CGRect(x: 106, y: 132, width: 71, height: 11))
        ])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 1, in: adventure) == "Friedhof von Crimlak")
        let numbered = text([section("Keller")], labels: [
            label("Bauer Hurd", CGRect(x: 100, y: 500, width: 37, height: 6)),
            label("Sandors", CGRect(x: 100, y: 480, width: 28, height: 6)),
            label("Der Keller", CGRect(x: 111, y: 144, width: 90, height: 20)),
            label("11", CGRect(x: 120, y: 124, width: 20, height: 18))
        ])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 1, in: numbered) == "Der Keller")
        // The labels of two rooms under each other are no title; the end of a curved place name is none either.
        let rooms = text([section("Tempel")], labels: [
            label("I Foyer", CGRect(x: 100, y: 300, width: 80, height: 20)),
            label("2 Konsultation", CGRect(x: 100, y: 278, width: 90, height: 20))
        ])
        #expect(AdventureMapNaming.printedTitle(on: rect, page: 1, in: rooms) != "I Foyer 2 Konsultation")
        #expect(!AdventureMapNaming.isTitle("won Ardell"))
        #expect(AdventureMapNaming.isTitle("Zwergenfestung"))
        #expect(!AdventureMapNaming.isStacked(CGRect(x: 300, y: 130, width: 70, height: 12), under: CGRect(x: 100, y: 144, width: 60, height: 13)))
        #expect(!AdventureMapNaming.isStacked(CGRect(x: 100, y: 130, width: 70, height: 30), under: CGRect(x: 100, y: 144, width: 60, height: 13)))
    }

    @Test("A level whose numbers the labels hardly show goes with the map that shows most of them; a drawing of one room does not")
    func claimingLevel() {
        let rooms = (1...8).map { section("\($0). Raum", page: 2) }
        let adventure = text(
            [section("HINTERGRUND", page: 1)] + rooms,
            labels: ["5", "8"].enumerated().map { index, text in
                AdventurePictureLabel(text: text, page: 1, bounds: CGRect(x: 100 + CGFloat(index) * 40, y: 200, width: 10, height: 20), picture: rect)
            }
        )
        let classification = AdventureClassification(segments: [], maps: [AdventureMapGroup(name: nil, sectionIndices: Array(1...8), evidence: [])])
        let drawing = CGRect(x: 500, y: 500, width: 100, height: 60)
        let pictures = [
            AdventurePicture(page: 1, name: "Hintergrund", use: .map(map: 1), pixelWidth: 600, pixelHeight: 800, data: Data([1]), bounds: rect),
            AdventurePicture(page: 2, name: "4. Raum", sectionIndex: 8, use: .map(map: 0), pixelWidth: 200, pixelHeight: 100, data: Data([1]), bounds: drawing)
        ]
        let result = AdventurePictureAssignment.claimingLevels(pictures, in: adventure, classification: classification)
        #expect(result[0].use == .map(map: 0))
        #expect(result[0].name.isEmpty)
        #expect(result[1].use == .adventure)
        #expect(result[1].name == "8. Raum")
        // Without a label on any picture nothing is claimed.
        let bare = text(adventure.sections)
        #expect(AdventurePictureAssignment.claimingLevels(pictures, in: bare, classification: classification) == pictures)
    }

    @Test("A level with no picture and no numbers on any goes with the only map the model found on the pages of its text")
    func claimingByPage() {
        let adventure = text((1...4).map { section("H\($0) Raum", page: 2) } + [section("Anderes", page: 5)])
        let group = AdventureMapGroup(name: "Hauptdeck", sectionIndices: [0, 1, 2, 3], evidence: [])
        let classification = AdventureClassification(segments: [], maps: [group])
        func picture(page: Int, map: Int) -> AdventurePicture {
            AdventurePicture(page: page, name: "Old", use: .map(map: map), pixelWidth: 10, pixelHeight: 10, data: Data([1]), bounds: rect)
        }
        let one = AdventurePictureAssignment.claimingLevels([picture(page: 2, map: 1), picture(page: 5, map: 2)], in: adventure, classification: classification)
        #expect(one.map(\.use) == [.map(map: 0), .map(map: 2)])
        #expect(one[0].name == "Hauptdeck")
        #expect(one[0].levelName == "Hauptdeck")
        // Two maps on its pages: nothing says which is its.
        let two = AdventurePictureAssignment.claimingLevels([picture(page: 2, map: 1), picture(page: 2, map: 2)], in: adventure, classification: classification)
        #expect(two.map(\.use) == [.map(map: 1), .map(map: 2)])
    }

    @Test("A picture that the model took from the maps is named by its section again; a map is not named by a line of a blurb")
    func namedByUse() {
        let adventure = text([section("Die Halle"), section("EINE FINSTERE MACHT, DIE SICH NACH RACHE SEHNT ..")])
        let classification = AdventureClassification(segments: [], maps: [])
        let picture = AdventurePicture(page: 1, name: "", sectionIndex: 0, use: .adventure, pixelWidth: 10, pixelHeight: 10, data: Data([1]))
        let map = AdventurePicture(page: 1, name: "Old", sectionIndex: 0, use: .map(map: 0), pixelWidth: 10, pixelHeight: 10, data: Data([1]))
        let blurb = AdventurePicture(page: 2, name: "Old", sectionIndex: 1, use: .map(map: 1), pixelWidth: 10, pixelHeight: 10, data: Data([1]))
        let kept = AdventurePicture(page: 1, name: "Keep", sectionIndex: 0, use: .adventure, pixelWidth: 10, pixelHeight: 10, data: Data([1]))
        let result = AdventurePictureAssignment.namingByUse([picture, map, blurb, kept], in: adventure, classification: classification)
        #expect(result.map(\.name) == ["Die Halle", "Die Halle", "", "Keep"])
    }

    @Test("A picture without a name of its own is called by the PDF")
    func unnamedPicture() {
        #expect(AdventurePictureAssignment.finalNames(["", "Gruft", ""], pdfName: "Asche") == ["Asche", "Asche – Gruft", "Asche 2"])
    }

    @Test("Two levels with rooms numbered from 1: the picture shows the level whose text is on its page")
    func closestLevelWins() {
        let adventure = text([
            section("1. Eingang", page: 1), section("2. Halle", page: 1), section("3. Lager", page: 1),
            section("1. Foyer", page: 3), section("2. Schmiede", page: 3), section("3. Bibliothek", page: 3)
        ])
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: nil, sectionIndices: [0, 1, 2], evidence: []),
            AdventureMapGroup(name: nil, sectionIndices: [3, 4, 5], evidence: [])
        ])
        let keys = ["1 Foyer", "2 Schmiede", "3 Bibliothek"].enumerated().map { index, text in
            AdventurePictureLabel(text: text, page: 3, bounds: CGRect(x: 100, y: 100 + CGFloat(index) * 50, width: 60, height: 10), picture: rect)
        }
        let withKeys = text(adventure.sections, labels: keys)
        #expect(AdventurePictureAssignment.map(shownBy: rect, page: 3, in: withKeys, classification: classification) == 1)
        #expect(AdventurePictureAssignment.map(shownBy: rect, page: 1, in: text(adventure.sections, labels: keys.map {
            AdventurePictureLabel(text: $0.text, page: 1, bounds: $0.bounds, picture: $0.picture)
        }), classification: classification) == 0)
    }

    @Test("Two levels with the same room numbers, as far from the picture: the level whose room names the picture shows")
    func roomNamesDecide() {
        let adventure = text([
            section("1 Eingang", page: 1), section("2 Halle", page: 1), section("3 Lager", page: 1),
            section("1 Foyer", page: 3), section("2 Schmiede", page: 3), section("3 Bibliothek", page: 3)
        ])
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: nil, sectionIndices: [0, 1, 2], evidence: []),
            AdventureMapGroup(name: nil, sectionIndices: [3, 4, 5], evidence: [])
        ])
        let labels = ["1 Foyer", "2 Schmiede", "3 Bibliothek"].enumerated().map { index, text in
            AdventurePictureLabel(text: text, page: 2, bounds: CGRect(x: 100, y: 100 + CGFloat(index) * 50, width: 60, height: 10), picture: rect)
        }
        let result = AdventurePictureAssignment.map(shownBy: rect, page: 2, in: text(adventure.sections, labels: labels), classification: classification)
        #expect(result == 1)
    }

    // MARK: - Headings

    @Test("A heading in capitals at the start of a paragraph is found; a sentence is not a heading")
    func leadingHeading() {
        #expect(AdventureMapNaming.leadingHeading(of: "ERSTE ETAGE Am Rand der Badewanne liegen Seife") == "ERSTE ETAGE")
        #expect(AdventureMapNaming.leadingHeading(of: "Am Rand der Badewanne") == nil)
        #expect(AdventureMapNaming.leadingHeading(of: "KELLER") == nil)
        #expect(AdventureMapNaming.leadingHeading(of: "") == nil)
    }

    @Test("Headings of levels are found in the titles and in paragraphs, in reading order, once")
    func headings() {
        let adventure = text([
            section("ERDGESCHOSS", page: 1, regions: [region("ERDGESCHOSS", page: 1, isTitle: true), region("ERSTE ETAGE Am Rand der Badewanne", page: 2)]),
            section("ZWEITE ETAGE", page: 2, regions: [region("ZWEITE ETAGE", page: 2, isTitle: true), region("ZWEITE ETAGE", page: 2, isTitle: true)]),
            section("Treppe zum Keller", page: 2, regions: [region("Treppe zum Keller", page: 2, isTitle: true)])
        ])
        let headings = AdventureMapNaming.headings(in: adventure)
        #expect(headings.map(\.level.name) == ["Erdgeschoss", "Erste Etage", "Zweite Etage"])
        #expect(headings.map(\.page) == [1, 2, 2])
    }

    // MARK: - Headings and maps

    private func tower() -> (AdventureText, AdventureClassification) {
        let adventure = text([
            section("ERDGESCHOSS", page: 1, regions: [region("ERDGESCHOSS", page: 1, isTitle: true), region("ERSTE ETAGE Am Rand", page: 2)]),
            section("ZWEITE ETAGE", page: 2, regions: [region("ZWEITE ETAGE", page: 2, isTitle: true)])
        ])
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: "ERDGESCHOSS", sectionIndices: [0], evidence: []),
            AdventureMapGroup(name: "ZWEITE ETAGE", sectionIndices: [1], evidence: [])
        ])
        return (adventure, classification)
    }

    @Test("As many maps as level headings on a page: the maps are the levels in reading order")
    func headingsNameMaps() {
        let (adventure, classification) = tower()
        let pictures = [
            map(1, at: rect, group: 2),
            // Both on page 2 got the group of the text next to them; the second map is the level of the second heading.
            map(2, at: CGRect(x: 320, y: 298, width: 236, height: 238), group: 0),
            map(2, at: CGRect(x: 320, y: 59, width: 235, height: 236), group: 1)
        ]
        // Page 1 has one heading and one map, page 2 two and two.
        let result = AdventureMapNaming.apply(to: pictures, text: adventure, classification: classification)
        #expect(result.map(\.name) == ["Erdgeschoss", "Erste Etage", "Zweite Etage"])
        #expect(result.map(\.levelName) == ["Erdgeschoss", "Erste Etage", "Zweite Etage"])
        // The ground floor is the group of the text with that title, the first floor has none and is a map of its own.
        #expect(result[0].use == .map(map: 0))
        #expect(result[1].use == .map(map: 3))
        #expect(result[2].use == .map(map: 1))
    }

    @Test("A page with more maps than headings keeps the names it has")
    func unequalCountsKeepNames() {
        let (adventure, classification) = tower()
        let pictures = [
            map(2, at: CGRect(x: 320, y: 298, width: 236, height: 238), group: 0),
            map(2, at: CGRect(x: 320, y: 59, width: 235, height: 236), group: 1),
            map(2, at: CGRect(x: 40, y: 59, width: 235, height: 236), group: 1)
        ]
        let result = AdventureMapNaming.apply(to: pictures, text: adventure, classification: classification)
        #expect(result.map(\.name) == ["Old", "Old", "Old"])
        #expect(result.map(\.levelName) == [nil, nil, nil])
    }

    @Test("A map that a level name already labels is not renamed")
    func labelledMapsStay() {
        let (adventure, classification) = tower()
        let result = AdventureMapNaming.apply(
            to: [map(1, at: rect, group: 0, levelName: "Erdgeschoss")], text: adventure, classification: classification
        )
        #expect(result[0].name == "Old")
    }
}
