// @copyright André Trettin

#if !os(tvOS)
import CoreGraphics
import Testing

@testable import GeneratorRPG

/// The pairing of what Vision read: its places lie between 0 and 1. See CODE_AUDIT_32 §5.2.
@Suite("Character sheet scan pairing")
struct CharacterSheetScanPairingTests {
    /// A line of a scan, placed as Vision places it, from points on a 600 × 800 page.
    private func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 40) -> PdfRecognizedLine {
        PdfRecognizedLine(text: text, rect: CGRect(x: x / 600, y: y / 800, width: width / 600, height: 10 / 800), confidence: 1)
    }

    private func pairs(_ lines: [PdfRecognizedLine]) -> [CharacterSheetPair] {
        let size = CGSize(width: 600, height: 800)
        return CharacterSheetPairing.pairs(of: CharacterSheetGeometryReader.pieces(of: lines, pageSize: size), page: 1, pageSize: size)
    }

    @Test("Two labels on each of two rows keep their own values")
    func rowsAndLabels() {
        let found = pairs([
            line("Name:", x: 60, y: 700), line("Mardos", x: 110, y: 700), line("Volk:", x: 300, y: 700), line("Gassner", x: 350, y: 700),
            line("Klasse:", x: 60, y: 660), line("Krieger", x: 110, y: 660), line("Stufe:", x: 300, y: 660), line("Drei", x: 350, y: 660),
        ])

        let values = Dictionary(found.map { ($0.label.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        #expect(values == ["name": "Mardos", "volk": "Gassner", "klasse": "Krieger", "stufe": "Drei"])
    }

    @Test("A picture stands for a page of the same shape")
    func picturePage() {
        #expect(CharacterSheetGeometryReader.pageSize(ofPicture: CGSize(width: 2105, height: 2977)).height == 842)
        #expect(CharacterSheetGeometryReader.pageSize(ofPicture: CGSize(width: 4000, height: 2000)) == CGSize(width: 842, height: 421))
        #expect(CharacterSheetGeometryReader.pageSize(ofPicture: .zero) == CGSize(width: 595, height: 842))
    }
}
#endif
