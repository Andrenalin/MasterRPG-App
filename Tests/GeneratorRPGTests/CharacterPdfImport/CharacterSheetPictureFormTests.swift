// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// A form printed as one picture, with the values typed over it.
@Suite("Character sheet picture form")
struct CharacterSheetPictureFormTests {
    private func value(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 20, height: CGFloat = 12) -> CharacterSheetPiece {
        CharacterSheetPiece(text: text, rect: CGRect(x: x, y: y, width: width, height: height), role: .value)
    }

    /// The four lines of a box.
    private func lines(of box: CGRect) -> [CGRect] {
        [
            CGRect(x: box.minX, y: box.minY, width: box.width, height: 0), CGRect(x: box.minX, y: box.maxY, width: box.width, height: 0),
            CGRect(x: box.minX, y: box.minY, width: 0, height: box.height), CGRect(x: box.maxX, y: box.minY, width: 0, height: box.height),
        ]
    }

    @Test("Lines written above each other in one box are one value, which is as large as the box")
    func stacked() {
        let box = CGRect(x: 100, y: 100, width: 120, height: 34)
        let fields = CharacterSheetPictureForm.asFields(
            [value("Unheil", x: 140, y: 104, width: 40), value("Adalbert", x: 135, y: 118, width: 50)], rules: lines(of: box), labels: []
        )
        #expect(fields.values.map(\.text) == ["Adalbert Unheil"])
        #expect(fields.values.first?.rect == box.insetBy(dx: 1, dy: 1))
        #expect(fields.remarks.isEmpty)
    }

    @Test("What is written beside the number of a box is a remark")
    func besideANumber() {
        let box = CGRect(x: 100, y: 100, width: 170, height: 30)
        let fields = CharacterSheetPictureForm.asFields(
            [value("350", x: 110, y: 108), value("Nächste 4: 600", x: 190, y: 108, width: 70)], rules: lines(of: box), labels: []
        )
        #expect(fields.values.map(\.text) == ["350"])
        #expect(fields.remarks.map(\.text) == ["Nächste 4: 600"])
    }

    @Test("Outside every box a number with its name below or beside it is a field, other text a remark")
    func outsideBoxes() {
        let labels = [CGRect(x: 95, y: 270, width: 40, height: 10), CGRect(x: 20, y: 200, width: 50, height: 20)]
        let fields = CharacterSheetPictureForm.asFields(
            [
                value("19", x: 105, y: 290, width: 10, height: 16), value("8", x: 120, y: 202, width: 8, height: 16),
                value("Einbetten", x: 400, y: 100, width: 40), value("2", x: 470, y: 100, width: 6),
            ],
            rules: [], labels: labels
        )
        #expect(fields.values.map(\.text) == ["19", "8"])
        #expect(fields.remarks.map(\.text) == ["Einbetten 2"])
    }

    @Test("A word drawn twice is read once")
    func doubles() {
        func word(_ x: CGFloat) -> PdfLayerWord {
            PdfLayerWord(text: "10", rect: CGRect(x: x, y: 50, width: 12, height: 14), continuation: nil, fontSize: 12, isBold: false, isItalic: false, fontName: "")
        }
        #expect(CharacterSheetPictureForm.withoutDoubles([word(100), word(100.5), word(130)]).count == 2)
    }

    @Test("A label in display type that was misread is set right", arguments: [
        ("ABWENR", "ABWEHR"), ("AB NENR", "ABWEHR"), ("ABWEHR", "ABWEHR"), ("Zwergisch", "Zwergisch"), ("LP", "LP"),
        ("GEGNERABWEMR +5", "GEGNERABWEHR +5"),
    ])
    func mended(read: String, label: String) {
        #expect(CharacterSheetPictureForm.mended(read) == label)
    }

    @Test("The title in display type, a web address and an explained formula are no labels")
    func artwork() {
        func label(_ text: String, y: CGFloat, height: CGFloat = 10) -> CharacterSheetPiece {
            CharacterSheetPiece(text: text, rect: CGRect(x: 100, y: y, width: 80, height: height), role: .label)
        }
        let kept = CharacterSheetPictureForm.withoutArtwork([
            label("DUNGEON SLAYERS", y: 700, height: 44), label("EIN ALTMODISCHES SPIEL", y: 695),
            label("VOLK", y: 600), label("KLASSE", y: 580), label("1 Gold = 10 Silber", y: 100), label("www.example.org", y: 40),
        ])
        #expect(kept.map(\.text) == ["VOLK", "KLASSE"])
    }
}
#endif
