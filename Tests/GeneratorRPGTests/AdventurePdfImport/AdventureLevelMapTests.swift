// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The maps of a tower: one picture for each floor, with the name of the floor printed on it, and a text that has a title for
/// most floors. The names of the maps are those printed names.
@Suite("Level maps from the labels of the pictures")
struct AdventureLevelMapTests {
    // MARK: - Level names

    @Test("A label is written like a name, with the number of the level", arguments: [
        ("ERDGESCHOSS", "Erdgeschoss", 0),
        ("1. STOCK", "1. Stock", 1),
        ("5. STOCK", "5. Stock", 5),
        ("EBENE 2", "Ebene 2", 2),
        ("KELLER", "Keller", -1)
    ])
    func labels(raw: String, name: String, number: Int) {
        let level = AdventureLevelName.label(from: raw)
        #expect(level == AdventureLevelName.Level(name: name, number: number))
    }

    @Test("A letter that OCR got wrong is repaired when the word is one edit from a level word")
    func repairsOcr() {
        #expect(AdventureLevelName.label(from: "4. STOCh")?.name == "4. Stock")
        #expect(AdventureLevelName.label(from: "ERDGESCHOS5")?.name == "Erdgeschoss")
    }

    @Test("A logo, a room key or a long line is no level")
    func notLevels() {
        for raw in ["DUNGEON", "2 HO", "1. Eingangshalle", "Sechs Stockwerke für unerschrockene Abenteurer der Stufen", "", "12"] {
            #expect(AdventureLevelName.label(from: raw) == nil, "\(raw)")
        }
    }

    @Test("The number of a level in the title of the text", arguments: [
        ("Erdgeschoss - Empfang", 0),
        ("ERSTER STOCK - GASTEC", 1),
        ("Zweiter Stock - Magiergemächer", 2),
        ("FÜNFTER STOCK - OBSERVATORIUM", 5),
        ("5. Stock", 5),
        ("Ebene 2", 2),
        ("Keller", -1),
        ("Das 1. Kellergeschoss", -1),
        ("Das 3. Kellergeschoss", -3),
        ("Zweites Untergeschoss", -1),
        ("2. Untergeschoss", -2)
    ])
    func numbers(title: String, number: Int) {
        #expect(AdventureLevelName.number(of: title) == number)
    }

    @Test("A title without a number has none; a level without a number is found by its name")
    func namesWithoutNumber() {
        #expect(AdventureLevelName.number(of: "Hauptdeck") == nil)
        let deck = AdventureLevelName.label(from: "HAUPTDECK")
        #expect(deck == AdventureLevelName.Level(name: "Hauptdeck", number: nil))
        #expect(AdventureLevelName.title("Hauptdeck - Brücke", names: deck!))
        #expect(!AdventureLevelName.title("Unterdeck", names: deck!))
    }

    // MARK: - Picture and text

    private static let report = AdventureTextReport(
        pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )

    private func text(_ titles: [String], labels: [AdventurePictureLabel] = []) -> AdventureText {
        AdventureText(
            sections: titles.enumerated().map { index, title in
                AdventureTextSection(title: title, content: "Text \(index)", firstPage: 1, lastPage: 1)
            },
            report: Self.report, labels: labels
        )
    }

    private let picture = CGRect(x: 51, y: 549, width: 241, height: 241)

    private func label(_ text: String, on rect: CGRect, page: Int = 1) -> AdventurePictureLabel {
        AdventurePictureLabel(text: text, page: page, bounds: CGRect(x: rect.midX, y: rect.midY, width: 40, height: 10), picture: rect)
    }

    @Test("A picture with the label of a level is the map of the text's level with that number")
    func mapOfGroup() {
        let adventure = text(["Der Turm", "Erster Stock - Gästequartiere", "Zweiter Stock - Magiergemächer"], labels: [label("1. STOCK", on: picture)])
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: "Erster Stock - Gästequartiere", sectionIndices: [1], evidence: []),
            AdventureMapGroup(name: "Zweiter Stock - Magiergemächer", sectionIndices: [2], evidence: [])
        ])
        let placement = AdventurePictureAssignment.placement(of: picture, page: 1, in: adventure, classification: classification)
        #expect(placement.use == .map(map: 0))
        #expect(placement.name == "1. Stock")
        #expect(placement.levelName == "1. Stock")
    }

    @Test("A level the text has no title for is a map of its own, behind the groups of the text")
    func standaloneMap() {
        let adventure = text(["Der Turm", "Zweiter Stock - Magiergemächer"], labels: [label("3. STOCK", on: picture)])
        let classification = AdventureClassification(segments: [], maps: [AdventureMapGroup(name: "Zweiter Stock", sectionIndices: [1], evidence: [])])
        let first = AdventurePictureAssignment.placement(of: picture, page: 1, in: adventure, classification: classification)
        let second = AdventurePictureAssignment.placement(of: picture, page: 1, in: adventure, classification: classification, standaloneMaps: 1)
        #expect(first.use == .map(map: 1))
        #expect(second.use == .map(map: 2))
    }

    @Test("A label of another picture, another page or a small part of the picture is no level label")
    func otherLabels() {
        let adventure = text(["Der Turm"], labels: [label("1. STOCK", on: CGRect(x: 400, y: 100, width: 100, height: 100))])
        let classification = AdventureClassification(segments: [], maps: [])
        #expect(AdventurePictureAssignment.level(labelling: picture, page: 1, in: adventure) == nil)
        let otherPage = text(["Der Turm"], labels: [label("1. STOCK", on: picture, page: 2)])
        #expect(AdventurePictureAssignment.level(labelling: picture, page: 1, in: otherPage) == nil)
        // A label of a picture that is much smaller than this one stands on a part of it.
        let part = text(["Der Turm"], labels: [label("1. STOCK", on: CGRect(x: 60, y: 560, width: 40, height: 40))])
        #expect(AdventurePictureAssignment.level(labelling: picture, page: 1, in: part) == nil)
        _ = classification
    }

    @Test("A map that a level name labels is named by it, without the name of the PDF")
    func namesWithoutPdfName() {
        let names = AdventurePictureAssignment.finalNames(["Erdgeschoss", "Hof", "Erdgeschoss"], pdfName: "Turm", levelNames: ["Erdgeschoss", nil, "Erdgeschoss"])
        #expect(names == ["Erdgeschoss", "Turm – Hof", "Erdgeschoss 2"])
    }

    // MARK: - Reader

    private func mapPicture(_ name: String, map: Int, page: Int, level: String? = nil) -> AdventurePicture {
        AdventurePicture(
            page: page, name: name, use: .map(map: map), pixelWidth: 400, pixelHeight: 400, data: Data([1]), levelName: level
        )
    }

    @Test("The reader makes a map of a picture without a group and puts the maps in the order of the pictures")
    func readerStandalone() {
        let adventure = text(["Erdgeschoss - Empfang", "Erster Stock - Gästequartiere"])
        let classification = AdventureClassification(segments: [], maps: [
            AdventureMapGroup(name: "Erdgeschoss - Empfang", sectionIndices: [0], evidence: []),
            AdventureMapGroup(name: "Erster Stock - Gästequartiere", sectionIndices: [1], evidence: [])
        ])
        let maps = AdventureMapReader.maps(in: adventure, classification: classification, pictures: [
            mapPicture("Erdgeschoss", map: 0, page: 1, level: "Erdgeschoss"),
            mapPicture("1. Stock", map: 1, page: 1, level: "1. Stock"),
            mapPicture("2. Stock", map: 2, page: 2, level: "2. Stock")
        ])
        #expect(maps.map(\.name) == ["Erdgeschoss", "1. Stock", "2. Stock"])
        #expect(maps.map(\.mapIndex) == [0, 1, 2])
        #expect(maps.last?.rooms.isEmpty == true)
        // The text of a level without room keys is the entry of its room, not the description of the Map.
        #expect(maps.first?.description.isEmpty == true)
        #expect(maps.first?.rooms.map(\.name) == ["Erdgeschoss - Empfang"])
        #expect(maps.first?.rooms.first?.content == "Text 0")
    }

    @Test("Of two pictures of a level, the one with its name on it is the map")
    func labelledPictureWins() {
        let pictures = [
            mapPicture("Drawing", map: 0, page: 1),
            AdventurePicture(page: 1, name: "Erdgeschoss", use: .map(map: 0), pixelWidth: 100, pixelHeight: 100, data: Data([1]), levelName: "Erdgeschoss")
        ]
        #expect(AdventureMapReader.largestPicture(ofMap: 0, in: pictures)?.index == 1)
    }

    // MARK: - Model answer

    @Test("The words of an answer give the kind of the picture", arguments: [
        ("map", PdfPictureKind.map), ("Map.", .map), ("A floor plan seen from above", .map),
        ("creature", .creature), ("This is a monster", .creature),
        ("statblock", .statBlock), ("stat block", .statBlock),
        ("illustration", .illustration), ("Landscape", .illustration),
        ("other", .other), ("logo", .other)
    ])
    func answers(answer: String, kind: PdfPictureKind) {
        #expect(PdfPictureKind.kind(fromAnswer: answer) == kind)
    }

    @Test("An answer without a kind gives none")
    func noKind() {
        #expect(PdfPictureKind.kind(fromAnswer: "I cannot say") == nil)
        #expect(PdfPictureKind.kind(fromAnswer: "") == nil)
    }

    @Test("The model finds a map the text does not know and takes the maps away from drawings, stat blocks and logos")
    func refinement() {
        var next = 5
        #expect(AdventurePictureRefinement.use(current: .adventure, kind: .map, hasLevelName: false, nextStandaloneMap: &next) == .map(map: 5))
        #expect(next == 6)
        #expect(AdventurePictureRefinement.use(current: .character(segment: 2), kind: .map, hasLevelName: false, nextStandaloneMap: &next) == .map(map: 6))
        #expect(AdventurePictureRefinement.use(current: .map(map: 1), kind: .map, hasLevelName: false, nextStandaloneMap: &next) == .map(map: 1))
        for kind in [PdfPictureKind.creature, .statBlock, .illustration, .other] {
            #expect(AdventurePictureRefinement.use(current: .map(map: 1), kind: kind, hasLevelName: false, nextStandaloneMap: &next) == .adventure, "\(kind)")
        }
        #expect(AdventurePictureRefinement.use(current: .character(segment: 2), kind: .creature, hasLevelName: false, nextStandaloneMap: &next) == .character(segment: 2))
    }

    @Test("A level name on the picture beats the model; no answer changes nothing")
    func labelBeatsModel() {
        var next = 5
        #expect(AdventurePictureRefinement.use(current: .map(map: 1), kind: .illustration, hasLevelName: true, nextStandaloneMap: &next) == .map(map: 1))
        #expect(AdventurePictureRefinement.use(current: .map(map: 1), kind: nil, hasLevelName: false, nextStandaloneMap: &next) == .map(map: 1))
        #expect(next == 5)
    }
}
