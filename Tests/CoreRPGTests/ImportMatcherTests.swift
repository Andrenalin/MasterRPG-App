// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

@Suite("What a PDF import finds in the library")
struct ImportMatcherTests {
    private func content(_ entries: [(String, String)], kind: String = "") -> ImportContent {
        ImportContent(kind: kind, entries: entries.map { ImportContent.Entry(name: $0.0, text: $0.1) })
    }

    @Test("Equal entries in any order are one item, whatever the targets of their links and their spaces")
    func equal() {
        let id = UUID()
        let new = content([("Volk", "Wähle [Volk](RPG://TABLES/0/11111111-1111-1111-1111-111111111111)."), ("Klasse", "Wähle.")])
        let old = content([("klasse", "Wähle."), ("VOLK", "Wähle  [Volk](RPG://TABLES/0/22222222-2222-2222-2222-222222222222). ")])

        #expect(ImportMatcher.match(new, among: [(id, old)], mayMerge: true) == .equal(id))
    }

    @Test("The same name with other entries is merged: what is lacking by name is told, the number of a step aside")
    func differs() {
        let id = UUID()
        let new = content([("1. Volk", "neu"), ("2. Klasse", "Wähle."), ("3. Talent", "Wähle.")])
        let old = content([("5. Volk", "alt"), ("Klasse", "Wähle.")])

        #expect(ImportMatcher.match(new, among: [(id, old)], mayMerge: true) == .differs(id, missing: [2]))
        // A made-up name says nothing about what the item is.
        #expect(ImportMatcher.match(new, among: [(id, old)], mayMerge: false) == .none)
    }

    @Test("A name used twice covers two entries")
    func twice() {
        let id = UUID()
        let new = content([("Talent", "a"), ("Talent", "b"), ("Talent", "c")])
        let old = content([("Talent", "a")])

        #expect(ImportMatcher.match(new, among: [(id, old)], mayMerge: true) == .differs(id, missing: [1, 2]))
    }

    @Test("Another kind, or nothing in common, stays a thing of its own")
    func apart() {
        let new = content([("1", "Schwert")], kind: "dice W20")

        #expect(ImportMatcher.match(new, among: [(UUID(), content([("1", "Schwert")], kind: "dice W6"))], mayMerge: true) == .none)
        #expect(ImportMatcher.match(new, among: [(UUID(), content([("2", "Axt")], kind: "dice W20"))], mayMerge: true) == .none)
    }

    @Test("The closest of several items of the name gets the entries")
    func closest() {
        let far = UUID()
        let near = UUID()
        let new = content([("a", ""), ("b", ""), ("c", "")])

        let match = ImportMatcher.match(
            new, among: [(far, content([("a", "")])), (near, content([("a", ""), ("b", "")]))], mayMerge: true
        )

        #expect(match == .differs(near, missing: [2]))
    }

    @Test("Two dice tables of one name and die with other texts stay two: their rolls say nothing")
    func otherDiceTable() {
        let id = UUID()
        let library = content([("1-10", "Ein Gerücht vom Hafen"), ("11-20", "Ein Gerücht vom Turm")], kind: "dice W20")
        let sameRolls = content([("1-10", "Ein Bettler"), ("11-20", "Eine Wache")], kind: "dice W20")
        let otherRolls = content([("1-5", "Ein Hund"), ("6-10", "Eine Katze"), ("11-20", "Eine Ratte")], kind: "dice W20")

        for new in [sameRolls, otherRolls] {
            let match = ImportMatcher.match(new, among: [(id, library)], mayMerge: true, minimumAgreement: 0.5, namesAreRolls: true)
            #expect(match == .none)
        }
    }

    @Test("A dice table that reads the same gets the rolls it lacks, but never one that the old table has already")
    func diceMerge() {
        let id = UUID()
        let library = content([("1-10", "Schwert"), ("11-14", "Schild")], kind: "dice W20")
        let more = content([("1-10", "Schwert"), ("11-14", "schild"), ("15-20", "Helm")], kind: "dice W20")
        let overlapping = content([("1-10", "Schwert"), ("11-14", "Schild"), ("14-20", "Helm")], kind: "dice W20")
        func match(_ new: ImportContent) -> ImportMatch {
            ImportMatcher.match(new, among: [(id, library)], mayMerge: true, minimumAgreement: 0.5, namesAreRolls: true)
        }

        #expect(match(more) == .differs(id, missing: [2]))
        #expect(match(overlapping) == .none)
    }

    @Test("A filled sheet is the Character of its name only when most values read the same")
    func sheetValues() {
        let id = UUID()
        let library = content([("Stärke", "14"), ("Geschick", "12"), ("Leben", "20"), ("Gold", "")])
        let again = content([("Stärke", "14"), ("Geschick", "12"), ("Leben", "20"), ("Gold", "5"), ("Talent", "Flink")])
        let other = content([("Stärke", "8"), ("Geschick", "17"), ("Leben", "20"), ("Gold", "")])

        #expect(ImportMatcher.match(again, among: [(id, library)], mayMerge: true, minimumAgreement: 0.75) == .differs(id, missing: [4]))
        #expect(ImportMatcher.match(other, among: [(id, library)], mayMerge: true, minimumAgreement: 0.75) == .none)
        // Without the requirement the names are enough, as for a stat block.
        #expect(ImportMatcher.match(other, among: [(id, library)], mayMerge: true) == .differs(id, missing: []))
    }

    @Test("Only what was not made is kept")
    func reuse() {
        let made = UUID()
        let kept = UUID()
        var reuse = ImportReuse()
        reuse.record(made, .made)
        reuse.record(kept, .merged(added: [ImportAddition(itemId: kept, entryId: made)]))
        reuse.record(kept, .reused)

        #expect(!reuse.keeps(made))
        #expect(reuse.keeps(kept))
        #expect(reuse.origin(of: kept).additions.map(\.entryId) == [made])
    }
}
