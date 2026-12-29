// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The values on the icons of a Dungeonslayers stat block, named by their place in the grid of the attributes.
@Suite("Adventure stat block icons")
struct AdventureStatIconsTests {
    /// The middles of the six places, as in the rule book.
    private static let places: [CGFloat] = [104, 140, 175, 211, 246, 282]

    private func word(_ text: String, at middle: CGFloat, y: CGFloat) -> PdfLayerWord {
        let width = CGFloat(text.count) * 6
        return PdfLayerWord(text: text, rect: CGRect(x: middle - width / 2, y: y, width: width, height: 12), fontSize: 11, isBold: false, isItalic: false)
    }

    /// The three attribute rows of a stat block: KÖR at 743, HÄ at 710.
    private func attributes() -> [PdfLayerWord] {
        [(743, ["KÖR:", "14", "AGI:", "7", "GEI:", "1"]), (727, ["ST:", "3", "BE:", "3", "VE:", "0"]), (710, ["HÄ:", "4", "GE:", "0", "AU:", "1"])]
            .flatMap { y, texts in
                zip(texts, Self.places).map { word($0, at: $1, y: CGFloat(y)) }
            }
    }

    /// The values of the icons, each at its place; `nil` is a pale icon.
    private func icons(_ values: [String?], y: CGFloat = 682) -> [PdfLayerWord] {
        zip(values, Self.places).compactMap { value, place in value.map { word($0, at: place, y: y) } }
    }

    /// The words that name icon values, and the words that were left as they are.
    private func read(_ words: [PdfLayerWord]) -> (named: [String], others: [PdfLayerWord]) {
        let result = AdventureStatIcons.named(words)
        return (result.filter { !words.contains($0) }.map(\.text), result.filter { words.contains($0) })
    }

    @Test("Each value is named by its place, in one word where the numbers stood")
    func named() throws {
        let numbers = icons(["168", "20", "10", "7", "19", nil])

        let result = AdventureStatIcons.named(attributes() + numbers)

        let word = try #require(result.last)
        #expect(word.text == "Lebenskraft: 168 Abwehr: 20 Initiative: 10 Laufen: 7 Schlagen: 19")
        #expect(word.rect == numbers.map(\.rect).reduce(CGRect.null) { $0.union($1) })
        #expect(Array(result.dropLast()) == attributes())
    }

    @Test("A value after a pale icon keeps its name; a dash is no value")
    func gaps() {
        let pale = read(attributes() + icons(["88", "14", "4", "3", nil, "12"]))
        let dash = read(attributes() + icons(["50", "12", "18", "7", "-", "6"]))

        #expect(pale.named == ["Lebenskraft: 88 Abwehr: 14 Initiative: 4 Laufen: 3 Schießen: 12"])
        #expect(dash.named == ["Lebenskraft: 50 Abwehr: 12 Initiative: 18 Laufen: 7 Schießen: 6"])
        #expect(dash.others == attributes())
    }

    @Test("Bonuses, halves and the value of a player's character are values")
    func forms() {
        let result = read(attributes() + icons(["22+2", "SCW", "6+1", "3,5", "13", nil]))

        #expect(result.named == ["Lebenskraft: 22+2 Abwehr: SCW Initiative: 6+1 Laufen: 3,5 Schlagen: 13"])
    }

    @Test("A swarm has dashes for attributes, and its icons are read all the same")
    func swarm() {
        let dashes = attributes().map { word in
            var word = word
            if Int(word.text) != nil { word.text = "-" }
            return word
        }

        let result = read(dashes + icons(["SCW", "SCW", "8", "7,5", "SCW", nil]))

        #expect(result.named == ["Lebenskraft: SCW Abwehr: SCW Initiative: 8 Laufen: 7,5 Schlagen: SCW"])
    }

    @Test("A row with other words, numbers between the places, too few numbers or too far down are no icon values")
    func notIcons() {
        let labelled = attributes() + icons(["GH:", "18", "GK:", "gr", "EP:", "206"])
        let between = attributes() + [word("1", at: 122, y: 682), word("2", at: 158, y: 682), word("3", at: 193, y: 682)]
        let few = attributes() + icons(["4", "5", nil, nil, nil, nil])
        let far = attributes() + icons(["168", "20", "10", "7", "19", nil], y: 560)

        for words in [labelled, between, few, far] {
            #expect(AdventureStatIcons.named(words) == words)
        }
    }

    @Test("Without the attribute rows nothing is taken")
    func noAttributes() {
        let words = icons(["168", "20", "10", "7", "19", nil])

        #expect(AdventureStatIcons.named(words) == words)
    }

    @Test("The named values become entries of the Character")
    func entries() throws {
        let parsed = try #require(AdventureStatBlockReader.parse(
            "KÖR: 14 AGI: 7 GEI: 1 ST: 3 BE: 3 VE: 0 HÄ: 4 GE: 0 AU: 1\n\nLebenskraft: 168 Abwehr: 20 Initiative: 10 Laufen: 3,5 Schießen: 19\n\nein Rest"
        ))
        let values = Dictionary(uniqueKeysWithValues: parsed.result.sections.flatMap(\.entries).map { ($0.name, $0.value) })

        #expect(values["Lebenskraft"] == "168")
        #expect(values["Abwehr"] == "20")
        #expect(values["Initiative"] == "10")
        #expect(values["Laufen"] == "3.5")
        #expect(values["Schießen"] == "19")
    }
}
