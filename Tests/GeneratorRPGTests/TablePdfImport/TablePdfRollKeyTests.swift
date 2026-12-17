// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Table PDF roll keys")
struct TablePdfRollKeyTests {
    @Test("A number is one roll, a range is a range of rolls", arguments: [
        ("7", 7...7), ("1-5", 1...5), ("11–13", 11...13), ("100", 100...100), ("2-3", 2...3)
    ])
    func rolls(text: String, expected: ClosedRange<Int>) {
        #expect(TablePdfRollKey.range(of: text) == expected)
    }

    @Test("Text and a backwards range are no key", arguments: ["Schwert", "5-3", "1.5", "", "W20", "a1"])
    func notKeys(text: String) {
        #expect(TablePdfRollKey.range(of: text) == nil)
    }

    @Test("A key is written as the PDF prints it")
    func text() {
        #expect(TablePdfRollKey.text(of: 7...7) == "7")
        #expect(TablePdfRollKey.text(of: 1...5) == "1-5")
    }

    @Test("A die is a count of dice and the sides", arguments: ["W20", "5W20", "2W10", "w6", "D20"])
    func isDie(text: String) {
        #expect(TablePdfRollKey.isDie(text))
    }

    @Test("Other words are not dice", arguments: ["Waffen", "20", "W", "WN1:", "Würfel"])
    func isNotDie(text: String) {
        #expect(!TablePdfRollKey.isDie(text))
    }
}
