#if !os(tvOS)
import CoreGraphics
import Foundation
import Testing
@testable import GeneratorRPG

@Suite("Character sheet tables and entries")
struct CharacterSheetTableTests {
    typealias Piece = CharacterSheetPiece

    static func label(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 40) -> Piece {
        Piece(text: text, rect: CGRect(x: x, y: y, width: width, height: 10), role: .label)
    }

    static func value(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 60) -> Piece {
        Piece(text: text, rect: CGRect(x: x, y: y, width: width, height: 12), role: .value)
    }

    static let page = CGSize(width: 600, height: 800)

    @Test("Values stacked under headers are the rows of a table, named by the first column")
    func tableRows() {
        let pieces = [
            Self.label("TALENT", x: 60, y: 700), Self.label("RANG", x: 130, y: 700, width: 20), Self.label("EFFEKT", x: 166, y: 700),
            Self.value("Flink", x: 60, y: 680), Self.value("I", x: 122, y: 680, width: 40), Self.value("Laufen +1", x: 162, y: 680),
            Self.value("Schütze", x: 60, y: 664), Self.value("I", x: 122, y: 664, width: 40), Self.value("+1 Schiessen", x: 162, y: 664),
        ]
        let pairs = CharacterSheetPairing.pairs(of: pieces, page: 2, pageSize: Self.page)
        #expect(pairs.map(\.label) == ["Flink", "Schütze"])
        #expect(pairs.map(\.value) == ["RANG: I; EFFEKT: Laufen +1", "RANG: I; EFFEKT: +1 Schiessen"])
        #expect(pairs.allSatisfy { $0.table == "TALENT" && $0.page == 2 })
    }

    @Test("A list of one column gives its rows without a value")
    func listRows() {
        let pieces = [
            Self.label("AUSRÜSTUNG", x: 60, y: 700),
            Self.value("Rope", x: 60, y: 680), Self.value("Torch", x: 60, y: 664),
        ]
        let pairs = CharacterSheetPairing.pairs(of: pieces, page: 1, pageSize: Self.page)
        #expect(pairs.map(\.label) == ["Rope", "Torch"])
        #expect(pairs.allSatisfy { $0.value.isEmpty && $0.table == "AUSRÜSTUNG" })
    }

    @Test("A value beside its label is that label's, not a table cell")
    func besideLabel() {
        let pieces = [
            Self.label("NAME", x: 60, y: 700), Self.value("Mardos", x: 110, y: 699),
            Self.label("VOLK", x: 60, y: 680), Self.value("Gassner", x: 110, y: 679),
        ]
        let pairs = CharacterSheetPairing.pairs(of: pieces, page: 1, pageSize: Self.page)
        #expect(pairs.map(\.label) == ["NAME", "VOLK"])
        #expect(pairs.map(\.value) == ["Mardos", "Gassner"])
        #expect(pairs.allSatisfy { $0.table.isEmpty })
    }

}
#endif
