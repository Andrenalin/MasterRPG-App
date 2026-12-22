// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG

/// An imported gamebook ("turn to 112") becomes a decision tree.
@Suite("Adventure gamebook")
struct AdventureGamebookTests {
    private let adventureId = UUID()

    /// Twelve numbered sections; each leads to the next, section 5 has two ways and section 12 none. An introduction comes first.
    private func book() -> [AdventureEntryModel] {
        var entries = [AdventureEntryModel(id: UUID(), name: "Introduction", content: "You are a thief in Port Blacksand.")]
        for number in 1...12 {
            let content: String
            switch number {
            case 5: content = "A guard blocks the alley. If you fight him, turn to 8. Otherwise turn to 9."
            case 12: content = "You escape with the treasure. The End."
            default: content = "You walk on through the dark. Go to \(number + 1)."
            }
            entries.append(AdventureEntryModel(id: UUID(), name: "\(number)", content: content))
        }
        return entries
    }

    @Test("Numbered sections with a way on become a tree: references are choices, the introduction leads to section 1")
    func convertsABook() throws {
        let entries = book()
        let converted = try #require(AdventureGamebook.converted(entries, adventureId: adventureId))
        let tree = try #require(CoMasterTree(title: "Book", entries: converted))

        #expect(tree.start.name == "Introduction")
        #expect(tree.start.options.map(\.label) == ["Begin the adventure"])
        #expect(tree.start.options.first?.targetId == entries[1].id)

        let five = try #require(tree.node(entries[5].id))
        #expect(five.text == "A guard blocks the alley.")
        #expect(five.options.map(\.label) == ["If you fight him", "Otherwise"])
        #expect(five.options.map(\.targetId) == [entries[8].id, entries[9].id])

        let one = try #require(tree.node(entries[1].id))
        #expect(one.text == "You walk on through the dark.")
        #expect(one.options.map(\.label) == ["Go to 2"])

        #expect(tree.endings.map(\.name) == ["12"])
        #expect(tree.node(entries[12].id)?.text == "You escape with the treasure. The End.")
        #expect(converted.map(\.id) == entries.map(\.id), "ids and order stay")
    }

    @Test("German references are read, too")
    func german() throws {
        var entries = [AdventureEntryModel(id: UUID(), name: "1", content: "Du stehst vor der Tür. Wenn du sie öffnest, gehe zu 2; sonst weiter bei 3.")]
        for number in 2...12 { entries.append(AdventureEntryModel(id: UUID(), name: "Abschnitt \(number)", content: "Weiter. Gehe zu 1.")) }
        let converted = try #require(AdventureGamebook.converted(entries, adventureId: adventureId))
        let tree = try #require(CoMasterTree(title: "Buch", entries: converted))
        #expect(tree.start.options.map(\.label) == ["Wenn du sie öffnest", "Sonst"])
        #expect(tree.start.options.map(\.targetId) == [entries[1].id, entries[2].id])
    }

    @Test("A reference to a section the book does not have stays text")
    func unknownSection() throws {
        var entries = book()
        entries[1].content = "The door is shut. Turn to 99."
        let converted = try #require(AdventureGamebook.converted(entries, adventureId: adventureId))
        #expect(converted[1].content == "The door is shut. Turn to 99.")
    }

    @Test("Section names are numbers, with or without a word before them")
    func sectionNumbers() {
        #expect(AdventureGamebook.sectionNumber(of: "112") == 112)
        #expect(AdventureGamebook.sectionNumber(of: "Section 12") == 12)
        #expect(AdventureGamebook.sectionNumber(of: "Abschnitt 7") == 7)
        #expect(AdventureGamebook.sectionNumber(of: "§ 3") == 3)
        #expect(AdventureGamebook.sectionNumber(of: "Introduction") == nil)
        #expect(AdventureGamebook.sectionNumber(of: "Page 3 of the story") == nil)
    }

    @Test("An adventure with few numbered sections, or without ways on, is no gamebook")
    func noBook() {
        #expect(AdventureGamebook.converted(Array(book().prefix(6)), adventureId: adventureId) == nil)
        let flat = (1...12).map { AdventureEntryModel(id: UUID(), name: "\($0)", content: "Just a room with nothing to say.") }
        #expect(AdventureGamebook.converted(flat, adventureId: adventureId) == nil)
    }
}
#endif
