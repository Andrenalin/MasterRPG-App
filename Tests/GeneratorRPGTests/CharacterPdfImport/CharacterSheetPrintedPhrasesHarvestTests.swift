#if !os(tvOS)
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Builds `CharacterSheetPrintedPhrases.phrases` from the evaluation sheets. Not a test of the
/// code: it writes the Swift file when `TEST_RUNNER_CHARACTER_PDF_HARVEST=<output path>` is set.
@MainActor
@Suite("Character sheet printed phrases harvest", .serialized)
struct CharacterSheetPrintedPhrasesHarvestTests {
    /// A text-only page's phrase is printed when this many sheets have it.
    static let minimumSheets = 4

    /// A phrase worth keeping: not a lone character and not a plain number (`+1`, `12`), which a
    /// sheet may print in one place and a player write in another.
    static func isPhrase(_ text: String) -> Bool {
        text.count > 1 && text.contains { $0.isLetter || $0.isNumber } && text.wholeMatch(of: #/[+\-]?\d+([.,]\d+)?/#) == nil
    }

    @Test("Writes the list of printed phrases")
    func harvest() throws {
        guard let path = ProcessInfo.processInfo.environment["CHARACTER_PDF_HARVEST"], !path.isEmpty else { return }
        var printed: Set<String> = []
        var written: Set<String> = []
        var flatSheets: [[(phrase: String, point: CGPoint)]] = []
        for file in CharacterSheetLibrary.sheets where !file.isImage {
            guard let document = PDFDocument(url: file.url) else { continue }
            var flat: [(phrase: String, point: CGPoint)] = []
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let widgets = CharacterSheetGeometryReader.widgetPieces(of: page)
                if widgets.count >= CharacterSheetGeometryReader.minimumFormFields {
                    for piece in CharacterSheetGeometryReader.textPieces(of: page, role: .label) { printed.insert(CharacterSheetPairVerifier.folded(piece.text)) }
                    for widget in widgets { written.insert(CharacterSheetPairVerifier.folded(widget.text)) }
                } else {
                    for piece in CharacterSheetGeometryReader.textPieces(of: page, role: .text) {
                        flat.append((CharacterSheetPairVerifier.folded(piece.text), CGPoint(x: piece.rect.minX, y: piece.rect.minY + CGFloat(index) * 10_000)))
                    }
                }
            }
            if !flat.isEmpty { flatSheets.append(flat) }
        }
        // A text-only sheet's phrase is printed when the same phrase stands at the same place on
        // several sheets (a template is printed at one place; written text moves).
        var positioned: [String: [CGPoint]] = [:]
        for (sheetIndex, sheet) in flatSheets.enumerated() {
            for entry in sheet where Self.isPhrase(entry.phrase) {
                var sheets = 1
                for (otherIndex, other) in flatSheets.enumerated() where otherIndex != sheetIndex {
                    if other.contains(where: { $0.phrase == entry.phrase && abs($0.point.x - entry.point.x) <= 6 && abs($0.point.y - entry.point.y) <= 6 }) { sheets += 1 }
                }
                guard sheets >= Self.minimumSheets else { continue }
                let known = positioned[entry.phrase, default: []]
                if !known.contains(where: { abs($0.x - entry.point.x) <= 3 && abs($0.y - entry.point.y) <= 3 }) {
                    positioned[entry.phrase, default: []].append(entry.point)
                }
            }
        }

        let phrases = printed
            .subtracting(written)
            .filter { Self.isPhrase($0) }
            .sorted()
        func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let body = phrases.map { "        \(quoted($0))," }.joined(separator: "\n")
        let positionedBody = positioned.keys.sorted().map { key in
            let numbers = positioned[key]!.flatMap { [Int($0.x.rounded()), Int($0.y.rounded())] }.map(String.init).joined(separator: ", ")
            return "        \(quoted(key)): [\(numbers)],"
        }.joined(separator: "\n")
        let source = """
        // @copyright André Trettin

        #if !os(tvOS)

        import CoreGraphics
        import Foundation

        /// Words and phrases that character sheets print, not write: the names of attributes, the
        /// headers of tables, the skills of a printed list. A text-only page (no form fields) has printed
        /// and written text in one font, so the layout alone cannot tell them apart; a phrase in this list
        /// is a label. The list is common words only (no character values), harvested by
        /// `CharacterSheetPrintedPhrasesHarvestTests` from the evaluation sheets: every printed label of a
        /// form (minus anything ever written into a field), and, for text-only sheets, every phrase that
        /// stands at the same place on several sheets. Entries are folded
        /// (`CharacterSheetPairVerifier.folded`).
        enum CharacterSheetPrintedPhrases {
            /// Whether `text` at `rect` on page `pageIndex` is printed.
            static func contains(_ text: String, at rect: CGRect, pageIndex: Int) -> Bool {
                let phrase = CharacterSheetPairVerifier.folded(text)
                if phrases.contains(phrase) { return true }
                guard let places = positioned[phrase] else { return false }
                let y = rect.minY + CGFloat(pageIndex) * 10_000
                return stride(from: 0, to: places.count - 1, by: 2).contains { abs(CGFloat(places[$0]) - rect.minX) <= 6 && abs(CGFloat(places[$0 + 1]) - y) <= 6 }
            }

            /// Printed on every sheet of a kind, wherever they stand.
            static let phrases: Set<String> = [
        \(body)
            ]

            /// Printed at these places (x, y pairs; y plus 10 000 per page) on text-only sheets.
            static let positioned: [String: [Int]] = [
        \(positionedBody)
            ]
        }

        #endif

        """
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        print("HARVEST \(phrases.count) phrases, \(positioned.count) positioned, \(flatSheets.count) text-only sheets")
    }
}
#endif
