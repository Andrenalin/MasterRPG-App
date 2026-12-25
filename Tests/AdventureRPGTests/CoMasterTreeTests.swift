// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG

/// Co-Master game: the decision tree read from the entries of an Adventure.
@Suite("Co-Master tree")
struct CoMasterTreeTests {
    private let adventureId = UUID()

    private func entryLink(_ name: String, to id: UUID) -> String {
        LinkBuilder.markdown(name: name, module: .adventure, itemId: adventureId, entryId: id)
    }

    private func mapLink(_ name: String, map: UUID, room: UUID? = nil) -> String {
        LinkBuilder.markdown(name: name, module: .map, itemId: map, entryId: room)
    }

    private func entry(_ id: UUID = UUID(), _ name: String, _ lines: [String]) -> AdventureEntryModel {
        AdventureEntryModel(id: id, name: name, content: lines.joined(separator: "\n"))
    }

    @Test("Questions and checks are read, and what leads nowhere is left out")
    func questionsAndChecks() throws {
        let answer = UUID(), open = UUID(), guards = UUID()
        let entries = [
            entry(UUID(), "Gate", [
                "A locked gate.",
                "❓ \(entryLink("Who holds the key?", to: answer))",
                "🎯 Pick Lock: hard",
                "✅ \(entryLink("The gate opens", to: open))",
                "❌ \(entryLink("The guards hear you", to: guards))",
                "🎯 Perception: extreme",
                "✅ \(entryLink("Gone", to: UUID()))"
            ]),
            entry(answer, "Answer", ["The smith."]),
            entry(open, "Open", ["You are in."]),
            entry(guards, "Guards", ["Halt!"])
        ]

        let tree = try #require(CoMasterTree(title: "Test", entries: entries))

        #expect(tree.start.text == "A locked gate.")
        #expect(tree.start.options.map(\.kind) == [.question])
        #expect(tree.start.checks.map(\.title) == ["Pick Lock: hard"])
        #expect(tree.start.checks.first?.success?.targetId == open)
        #expect(tree.start.checks.first?.failure?.targetId == guards)
        #expect(tree.reachableIds.count == 4)
        #expect(!tree.start.isEnding)
    }

    @Test("The first entry is the start, its text has the links as names and the choices are taken out of it")
    func startAndChoices() throws {
        let food = UUID(), host = UUID(), run = UUID()
        let entries = [
            entry(UUID(), "Tavern", [
                "You sit in the tavern of the [Rusty Bell](RPG://VALUES/0/\(UUID().uuidString)).",
                "",
                "→ \(entryLink("Order food", to: food))",
                "→ \(entryLink("Speak to the host", to: host))",
                "→ \(entryLink("Run away", to: run))"
            ]),
            entry(food, "Food", ["The stew is good.", "→ \(entryLink("Leave", to: run))"]),
            entry(host, "Host", ["He nods.", "→ \(entryLink("Leave", to: run))"]),
            entry(run, "Outside", ["You are gone."])
        ]
        let tree = try #require(CoMasterTree(title: "Test", entries: entries))

        #expect(tree.startId == entries[0].id)
        #expect(tree.start.text == "You sit in the tavern of the Rusty Bell.")
        #expect(tree.start.options.map(\.label) == ["Order food", "Speak to the host", "Run away"])
        #expect(tree.start.options.map(\.targetId) == [food, host, run])
        #expect(!tree.start.hasMap)
        #expect(tree.endings.map(\.name) == ["Outside"])
        #expect(tree.reachableIds.count == 4)
    }

    @Test("A line that is only a map link makes the step a place; the first Map and its room are where the party enters")
    func mapStep() throws {
        let cellar = UUID(), upstairs = UUID(), room = UUID(), place = UUID(), start = UUID()
        let entries = [
            entry(start, "Start", ["Begin.", "→ \(entryLink("Down", to: place))"]),
            entry(place, "The cellar", [
                "It smells of old wine.",
                mapLink("Cellar", map: cellar, room: room),
                "- \(mapLink("Upstairs", map: upstairs))",
                "→ \(entryLink("Climb out", to: start))",
                "↩ \(entryLink("Run", to: start))"
            ])
        ]
        let tree = try #require(CoMasterTree(title: "Test", entries: entries))
        let node = try #require(tree.node(place))

        #expect(node.mapIds == [cellar, upstairs])
        #expect(node.startRoomId == room)
        #expect(node.text == "It smells of old wine.")
        #expect(node.options.map(\.kind) == [.go, .retreat])
        #expect(node.hasMap)
    }

    @Test("A choice to an entry that does not exist is dropped; without any choice the Adventure is no tree")
    func danglingAndPlain() throws {
        let start = UUID(), other = UUID()
        let tree = try #require(CoMasterTree(title: "Test", entries: [
            entry(start, "Start", ["→ \(entryLink("There", to: other))", "→ \(entryLink("Nowhere", to: UUID()))"]),
            entry(other, "Other", ["The end."])
        ]))
        #expect(tree.start.options.map(\.label) == ["There"])

        #expect(CoMasterTree(title: "Plain", entries: [entry(UUID(), "One", ["Just text."]), entry(UUID(), "Two", ["More text."])]) == nil)
        #expect(CoMasterTree(title: "Empty", entries: []) == nil)
        #expect(CoMasterTree(title: "Dropped", entries: [entry(UUID(), "One", ["→ \(entryLink("Gone", to: UUID()))"])]) == nil)
    }

    @Test("A choice to another module or with a broken address is text, not a choice")
    func foreignLinks() throws {
        let start = UUID(), next = UUID()
        let tree = try #require(CoMasterTree(title: "Test", entries: [
            entry(start, "Start", [
                "→ [A hero](RPG://VALUES/0/\(UUID().uuidString)/\(UUID().uuidString))",
                "→ no link at all",
                "→ \(entryLink("Go on", to: next))"
            ]),
            entry(next, "Next", ["End."])
        ]))
        #expect(tree.start.options.map(\.label) == ["Go on"])
    }

    @Test("A step that cannot be reached from the start is not reachable")
    func unreachable() throws {
        let start = UUID(), next = UUID(), lost = UUID()
        let tree = try #require(CoMasterTree(title: "Test", entries: [
            entry(start, "Start", ["→ \(entryLink("Go on", to: next))"]),
            entry(next, "Next", ["End."]),
            entry(lost, "Lost", ["Nobody comes here."])
        ]))
        #expect(tree.reachableIds == [start, next])
        #expect(tree.endings.map(\.name) == ["Next", "Lost"])
    }

    @Test("A Table linked in the text of a step is kept for the host to roll, each Table once, and stays a name in the text")
    func tableLinks() throws {
        let loot = UUID(), other = UUID(), next = UUID()
        let entries = [
            entry(UUID(), "Start", ["Begin.", "→ \(entryLink("On", to: next))"]),
            entry(next, "Ending", [
                "Well done. Loot to roll: \(LinkBuilder.markdown(name: "Loot: Bells", module: .table, itemId: loot))",
                "Again: \(LinkBuilder.markdown(name: "Loot: Bells", module: .table, itemId: loot)) and \(LinkBuilder.markdown(name: "Rumors", module: .table, itemId: other))",
                "A [Person](RPG://VALUES/0/\(UUID().uuidString))."
            ])
        ]
        let tree = try #require(CoMasterTree(title: "Test", entries: entries))
        let ending = try #require(tree.node(next))
        #expect(ending.tables == [CoMasterTree.TableLink(id: loot, name: "Loot: Bells"), CoMasterTree.TableLink(id: other, name: "Rumors")])
        #expect(ending.text.contains("Loot to roll: Loot: Bells"))
        #expect(tree.start.tables.isEmpty)
    }
}
#endif
