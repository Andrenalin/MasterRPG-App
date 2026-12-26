// @copyright André Trettin

#if !os(tvOS)

import Testing

/// The scorer of the character sheet evaluation, which only runs on request, checked on every run.
@Suite("Character sheet pair scoring")
struct CharacterSheetPairsScoringTests {
    private func pair(_ label: String, _ value: String, table: String = "") -> CharacterSheetPairKey {
        CharacterSheetPairKey(label: label, value: value, table: table)
    }

    @Test("Case, accents, spacing, a decimal comma and a closing mark do not matter")
    func normalization() {
        #expect(pair("Stärke:", "1,5 ") == pair("  STARKE", "1.5"))
        #expect(pair("Volk", "Gassner") != pair("Volk", "Gassner", table: "Talente"))
    }

    @Test("A pair that stands twice has to be found twice")
    func multiset() {
        let expected = [pair("A", "1"), pair("A", "1")]

        let once = CharacterSheetPairsScoring.score(expected: expected, found: [pair("A", "1")])
        #expect(once.right == 1)
        #expect(once.missing.count == 1)
        #expect(once.extra.isEmpty)
        #expect(!once.isPassing)

        let twice = CharacterSheetPairsScoring.score(expected: expected, found: expected)
        #expect(twice.isPerfect)
        #expect(twice.isPassing)
    }

    @Test("Extra pairs fail a sheet, ignored ones do not")
    func extras() {
        let expected = [pair("A", "1")]
        let found = [pair("A", "1"), pair("B", "2")]

        let counted = CharacterSheetPairsScoring.score(expected: expected, found: found)
        #expect(counted.extra.count == 1)
        #expect(!counted.isPassing)

        let ignored = CharacterSheetPairsScoring.score(expected: expected, found: found, ignored: [pair("B", "2")])
        #expect(ignored.isPerfect)
    }

    @Test("A sheet passes with 95% of its pairs and not with less")
    func share() {
        let expected = (1...20).map { pair("L\($0)", "\($0)") }

        #expect(CharacterSheetPairsScoring.score(expected: expected, found: Array(expected.dropLast())).isPassing)
        #expect(!CharacterSheetPairsScoring.score(expected: expected, found: Array(expected.dropLast(2))).isPassing)
    }
}

#endif
