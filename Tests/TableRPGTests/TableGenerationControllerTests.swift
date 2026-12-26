// @copyright André Trettin

import CoreRPG
@testable import DiceRPG
import Foundation
@testable import PdfRPG
import Testing
@testable import TableRPG

@MainActor
@Suite("Table generation")
struct TableGenerationControllerTests {
    struct SelectorCase: Sendable, CustomTestStringConvertible {
        let name: String
        let expected: ClosedRange<Int>?

        var testDescription: String { name }
    }

    @Test(arguments: [
        SelectorCase(name: "1", expected: 1...1),
        SelectorCase(name: "1-3", expected: 1...3),
        SelectorCase(name: "**4 – 6**", expected: 4...6),
        SelectorCase(name: "10 Goblins", expected: 10...10),
        SelectorCase(name: "Mace", expected: nil)
    ])
    func parsesEntrySelectors(testCase: SelectorCase) {
        // Given
        let controller = makeRoot().generationController

        // When
        let result = controller.selectorRange(for: testCase.name)

        // Then
        #expect(result == testCase.expected)
    }

    @Test("A list table is rolled by position; a leading number in a name is not a range (CODE_AUDIT_21 §5.18)")
    func listTableIgnoresNumericNames() throws {
        let controller = makeRoot().generationController
        let entries = [
            TableGenerationEntry(id: .fixture2, name: "2 Wolves", content: "", tableLinks: []),
            TableGenerationEntry(id: .fixture3, name: "5 Orcs", content: "", tableLinks: []),
            TableGenerationEntry(id: .fixture4, name: "A Dragon", content: "", tableLinks: [])
        ]
        let list = TableGenerationOccurrence(tableId: .fixture5, tableName: "Encounters", tableType: .list, diceId: nil, entries: entries, depth: 0, tablePath: [])

        #expect(controller.matchingEntry(for: 1, in: list)?.id == entries[0].id)
        #expect(controller.matchingEntry(for: 2, in: list)?.id == entries[1].id, "\"5 Orcs\" could never be rolled")
        #expect(controller.matchingEntry(for: 3, in: list)?.id == entries[2].id)

        // In a dice table the names are ranges, also for a result a player rolled and sent.
        let ranged = TableGenerationOccurrence(tableId: .fixture5, tableName: "Encounters", tableType: .dice, diceId: nil, entries: entries, depth: 0, tablePath: [])
        #expect(controller.matchingEntry(for: 2, in: ranged)?.id == entries[0].id)
        #expect(controller.matchingEntry(for: 5, in: ranged)?.id == entries[1].id)
    }

    @Test("A table with a linked Dice matches ranges although its type is still .list (CODE_AUDIT §5.3)")
    func linkedDiceMakesRangesApply() {
        let controller = makeRoot().generationController
        let entries = [
            TableGenerationEntry(id: .fixture2, name: "1-5", content: "", tableLinks: []),
            TableGenerationEntry(id: .fixture3, name: "6-10", content: "", tableLinks: []),
            TableGenerationEntry(id: .fixture4, name: "11-20", content: "", tableLinks: [])
        ]
        // The editor only sets `diceId`; `tableType` stays at its `.list` default.
        let table = TableGenerationOccurrence(tableId: .fixture5, tableName: "Loot", tableType: .list, diceId: UUID(), entries: entries, depth: 0, tablePath: [])

        #expect(controller.matchingEntry(for: 3, in: table)?.id == entries[0].id)
        #expect(controller.matchingEntry(for: 6, in: table)?.id == entries[1].id)
        #expect(controller.matchingEntry(for: 17, in: table)?.id == entries[2].id, "a d20 result beyond the entry count must still resolve")
        #expect(controller.matchingEntry(for: 21, in: table) == nil)
    }

    @Test("Without a Dice a table stays positional even when its names look like ranges' lower ends")
    func noDiceStaysPositional() {
        let controller = makeRoot().generationController
        let entries = [
            TableGenerationEntry(id: .fixture2, name: "5 Orcs", content: "", tableLinks: []),
            TableGenerationEntry(id: .fixture3, name: "2 Wolves", content: "", tableLinks: [])
        ]
        let table = TableGenerationOccurrence(tableId: .fixture5, tableName: "Encounters", tableType: .list, diceId: nil, entries: entries, depth: 0, tablePath: [])

        #expect(controller.matchingEntry(for: 1, in: table)?.id == entries[0].id)
        #expect(controller.matchingEntry(for: 2, in: table)?.id == entries[1].id)
    }

    @Test("Selecting an entry appends every linked table and deselecting restores siblings")
    func selectionExpandsAndCollapsesEveryLinkedTable() throws {
        // Given
        let root = makeRoot()
        let childA = TableModel(
            id: .fixture2,
            name: "Material",
            entries: [TableEntryModel.fixture(id: .fixture3, name: "1", content: "Iron")]
        )
        let childB = TableModel(
            id: .fixture4,
            name: "Condition",
            entries: [TableEntryModel.fixture(id: .fixture5, name: "1", content: "Ancient")]
        )
        root.itemController.replace(model: childA, isInsert: true)
        root.itemController.replace(model: childB, isInsert: true)

        let linkedEntry = TableEntryModel.fixture(
            id: .fixturePhoto,
            name: "1",
            content: "\(root.linkController.generateLink(itemId: childA.id)) \(root.linkController.generateLink(itemId: childB.id))"
        )
        let otherEntry = TableEntryModel.fixture(
            id: .fixtureAudio,
            name: "2",
            content: "Plain"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Weapon",
            diceId: .fixtureMap,
            entries: [linkedEntry, otherEntry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When
        root.generationController.select(
            entryId: linkedEntry.id,
            in: model.root,
            model: model
        )

        // Then
        #expect(model.root.visibleEntries.map(\.id) == [linkedEntry.id])
        #expect(model.root.children.map(\.tableId) == [childA.id, childB.id])
        #expect(model.occurrences.count == 3)
        // Both children stem from the same entry's multiple table links, so
        // the UI can nest them directly under that entry.
        #expect(model.root.children.map(\.sourceEntryId) == [linkedEntry.id, linkedEntry.id])

        // When
        root.generationController.select(
            entryId: linkedEntry.id,
            in: model.root,
            model: model
        )

        // Then
        #expect(model.root.visibleEntries.map(\.id) == [linkedEntry.id, otherEntry.id])
        #expect(model.root.children.isEmpty)
        #expect(model.occurrences.count == 1)
    }

    @Test("Selecting a sibling entry in a multi-select table preserves an already-selected entry's nested decisions")
    func multiSelectSiblingChoiceKeepsExistingChildDecisions() throws {
        // Given
        let root = makeRoot()
        let childAFirst = TableEntryModel.fixture(id: .fixture5, name: "1", content: "Silver")
        let childASecond = TableEntryModel.fixture(id: .fixtureAudio, name: "2", content: "Copper")
        let childA = TableModel(
            id: .fixture2,
            name: "Material",
            entries: [childAFirst, childASecond]
        )
        let childB = TableModel(
            id: .fixture4,
            name: "Condition",
            entries: [TableEntryModel.fixture(id: .fixture3, name: "1", content: "Ancient")]
        )
        root.itemController.replace(model: childA, isInsert: true)
        root.itemController.replace(model: childB, isInsert: true)

        let firstEntry = TableEntryModel.fixture(
            id: .fixturePhoto,
            name: "Ring",
            content: root.linkController.generateLink(itemId: childA.id)
        )
        let secondEntry = TableEntryModel.fixture(
            id: .fixtureMap,
            name: "Amulet",
            content: root.linkController.generateLink(itemId: childB.id)
        )
        let table = TableModel(
            id: .fixture1,
            name: "Jewelry",
            entries: [firstEntry, secondEntry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When: select the first entry and drill into its generated table.
        root.generationController.select(
            entryId: firstEntry.id,
            in: model.root,
            model: model
        )
        let firstChild = try #require(model.root.children.first)
        root.generationController.select(
            entryId: childAFirst.id,
            in: firstChild,
            model: model
        )

        // When: selecting the second (sibling) entry in the multi-select table.
        root.generationController.select(
            entryId: secondEntry.id,
            in: model.root,
            model: model
        )

        // Then: the first entry's child occurrence and its nested decision
        // survive untouched; only the second entry's child is newly added.
        #expect(model.root.children.count == 2)
        let survivingFirstChild = try #require(
            model.root.children.first { $0.sourceEntryId == firstEntry.id }
        )
        #expect(survivingFirstChild.id == firstChild.id)
        #expect(survivingFirstChild.selectedEntries.map(\.id) == [childAFirst.id])
        #expect(model.root.children.contains { $0.sourceEntryId == secondEntry.id })
    }

    @Test("An entry that links the same table twice keeps two distinct children when a sibling is selected (CODE_AUDIT §5.8)")
    func duplicateLinksKeepDistinctChildren() throws {
        // Given
        let root = makeRoot()
        let material = TableModel(
            id: .fixture2,
            name: "Material",
            entries: [TableEntryModel.fixture(id: .fixture5, name: "1", content: "Silver")]
        )
        let other = TableModel(
            id: .fixture4,
            name: "Condition",
            entries: [TableEntryModel.fixture(id: .fixture3, name: "1", content: "Ancient")]
        )
        root.itemController.replace(model: material, isInsert: true)
        root.itemController.replace(model: other, isInsert: true)
        let materialLink = root.linkController.generateLink(itemId: material.id)
        let twice = TableEntryModel.fixture(id: .fixturePhoto, name: "Pair", content: "\(materialLink) and \(materialLink)")
        let sibling = TableEntryModel.fixture(
            id: .fixtureMap,
            name: "Amulet",
            content: root.linkController.generateLink(itemId: other.id)
        )
        let table = TableModel(id: .fixture1, name: "Jewelry", entries: [twice, sibling])
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When
        root.generationController.select(entryId: twice.id, in: model.root, model: model)
        let childrenBefore = model.root.children.filter { $0.sourceEntryId == twice.id }
        root.generationController.select(entryId: sibling.id, in: model.root, model: model)
        let childrenAfter = model.root.children.filter { $0.sourceEntryId == twice.id }

        // Then
        try #require(childrenBefore.count == 2, "the fixture must link the table twice")
        #expect(childrenAfter.map(\.id) == childrenBefore.map(\.id))
        #expect(Set(childrenAfter.map(\.id)).count == 2, "each link keeps its own child")
    }

    @Test("The outcome mirrors the on-screen nesting: nested picks join with '/', sibling picks join with ','")
    func outcomeMirrorsNestedSelectionStructure() throws {
        // Given
        let root = makeRoot()
        let subentry = TableEntryModel.fixture(id: .fixture5, name: "1", content: "Subentry")
        let material = TableModel(
            id: .fixture2,
            name: "Material",
            entries: [subentry]
        )
        root.itemController.replace(model: material, isInsert: true)

        // Content combines its own text with the table link, since a link
        // is what registers the nested "Material" generation — a real
        // designer would word an entry the same way, e.g. "First, made of
        // [Material](...)".
        let first = TableEntryModel.fixture(
            id: .fixturePhoto,
            name: "First",
            content: "First \(root.linkController.generateLink(itemId: material.id))"
        )
        let second = TableEntryModel.fixture(
            id: .fixtureMap,
            name: "Second",
            content: "Second"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Table",
            entries: [first, second]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When: only "first" is selected.
        root.generationController.select(entryId: first.id, in: model.root, model: model)

        // Then: a single selection is shown as its raw content (the link's
        // display name inlined, same as everywhere else in the app).
        #expect(model.currentOutcome == "First Material")

        // When: drilling into "first" and selecting its nested "subentry".
        let firstChild = try #require(model.root.children.first)
        root.generationController.select(entryId: subentry.id, in: firstChild, model: model)

        // Then: the nested pick is appended to its parent entry with " / ".
        #expect(model.currentOutcome == "Table: First Material / Subentry")

        // When: selecting the sibling "second" entry too.
        root.generationController.select(entryId: second.id, in: model.root, model: model)

        // Then: the sibling pick joins the same line with ", ".
        #expect(model.currentOutcome == "Table: First Material / Subentry, Second")
    }

    @Test("A Table without Dice supports multiple selections and explicit hiding")
    func noDiceTableSupportsMultipleSelections() {
        // Given
        let root = makeRoot()
        let rope = TableEntryModel.fixture(
            id: .fixture2,
            name: "Rope",
            content: "Rope"
        )
        let torch = TableEntryModel.fixture(
            id: .fixture3,
            name: "Torch",
            content: "Torch"
        )
        let rations = TableEntryModel.fixture(
            id: .fixture4,
            name: "Rations",
            content: "Rations"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Equipment",
            entries: [rope, torch, rations]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When
        root.generationController.hide(
            entryId: rope.id,
            in: model.root,
            model: model
        )
        root.generationController.hide(
            entryId: torch.id,
            in: model.root,
            model: model
        )

        // Then
        #expect(
            !root.generationController.canHide(
                entryId: rations.id,
                in: model.root
            )
        )

        // Given
        root.generationController.reset(
            occurrence: model.root,
            model: model
        )

        // When
        root.generationController.select(
            entryId: rope.id,
            in: model.root,
            model: model
        )
        root.generationController.select(
            entryId: torch.id,
            in: model.root,
            model: model
        )

        // Then
        #expect(model.root.visibleEntries.map(\.id) == [rope.id, torch.id, rations.id])
        #expect(model.root.selectedEntries.map(\.id) == [rope.id, torch.id])
        #expect(model.canConfirm)
        // `rations` has no decision yet (neither selected nor hidden), so
        // this is confirmable but not yet "fully decided".
        #expect(!model.isFullyDecided)

        // When
        root.generationController.hide(
            entryId: rations.id,
            in: model.root,
            model: model
        )

        // Then
        #expect(model.root.hiddenEntryIds == [rations.id])
        #expect(model.canConfirm)
        // Every entry now has an explicit decision.
        #expect(model.isFullyDecided)
        #expect(model.summary?.selections.map(\.entryId) == [rope.id, torch.id])
        #expect(model.summary?.value == "Equipment: Rope, Torch")

        // When
        root.generationController.apply(
            result: 3,
            to: model.root,
            model: model
        )

        // Then
        #expect(model.root.selectedEntries.map(\.id) == [rations.id])
        #expect(model.root.hiddenEntryIds.isEmpty)
        #expect(model.root.visibleEntries.map(\.id) == [rope.id, torch.id, rations.id])
        #expect(model.summary?.value == "Rations")
    }

    @Test("Rolling a single-entry table always resolves its only entry")
    func singleEntryTableAlwaysResolves() {
        // Given: a table with exactly one entry and no dedicated dice — the
        // exact configuration that CODE_AUDIT §5.3 found had a ~50% chance
        // of hitting "Roll 2 does not match an entry" instead of resolving.
        let root = makeRoot()
        let onlyEntry = TableEntryModel.fixture(
            id: .fixture2,
            name: "Only",
            content: "Only"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Table",
            entries: [onlyEntry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When
        let result = root.generationController.roll(occurrence: model.root, model: model)

        // Then: deterministic (no dice involved for a single entry), so a
        // single call is enough to catch a regression, not just a flaky one.
        #expect(result == 1)
        #expect(model.errorMessage == nil)
        #expect(model.root.selectedEntryIds == [onlyEntry.id])
    }

    @Test("Changing a parent selection resets linked Table decisions")
    func parentSelectionChangeResetsChildren() throws {
        // Given
        let root = makeRoot()
        let childFirst = TableEntryModel.fixture(
            id: .fixture3,
            name: "First",
            content: "First"
        )
        let childSecond = TableEntryModel.fixture(
            id: .fixture4,
            name: "Second",
            content: "Second"
        )
        let child = TableModel(
            id: .fixture2,
            name: "Child",
            entries: [childFirst, childSecond]
        )
        root.itemController.replace(model: child, isInsert: true)

        let linkedEntry = TableEntryModel.fixture(
            id: .fixturePhoto,
            name: "Linked",
            content: root.linkController.generateLink(itemId: child.id)
        )
        let plainEntry = TableEntryModel.fixture(
            id: .fixtureAudio,
            name: "Plain",
            content: "Plain"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Root",
            diceId: .fixtureMap,
            entries: [linkedEntry, plainEntry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)
        root.generationController.select(
            entryId: linkedEntry.id,
            in: model.root,
            model: model
        )
        let originalChild = try #require(model.root.children.first)
        root.generationController.select(
            entryId: childFirst.id,
            in: originalChild,
            model: model
        )
        root.generationController.hide(
            entryId: childSecond.id,
            in: originalChild,
            model: model
        )
        #expect(originalChild.isResolved)

        // When
        root.generationController.select(
            entryId: plainEntry.id,
            in: model.root,
            model: model
        )
        root.generationController.select(
            entryId: linkedEntry.id,
            in: model.root,
            model: model
        )

        // Then
        let rebuiltChild = try #require(model.root.children.first)
        #expect(rebuiltChild.id != originalChild.id)
        #expect(rebuiltChild.selectedEntryIds.isEmpty)
        #expect(rebuiltChild.hiddenEntryIds.isEmpty)
        #expect(!rebuiltChild.isResolved)
    }

    @Test("A roll replaces a different selection and preserves the same result")
    func rollResultReplacesSelection() {
        // Given
        let root = makeRoot()
        let first = TableEntryModel.fixture(
            id: .fixture2,
            name: "1-3",
            content: "Mace"
        )
        let second = TableEntryModel.fixture(
            id: .fixture3,
            name: "4-6",
            content: "Sword"
        )
        let table = TableModel(
            id: .fixture1,
            name: "Weapon",
            tableType: .dice,
            diceId: .fixtureMap,
            entries: [first, second]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)
        root.generationController.select(
            entryId: first.id,
            in: model.root,
            model: model
        )

        // When
        root.generationController.apply(
            result: 5,
            to: model.root,
            model: model
        )
        root.generationController.apply(
            result: 5,
            to: model.root,
            model: model
        )

        // Then
        #expect(model.root.selectedEntries.map(\.id) == [second.id])
        #expect(model.root.lastRoll == 5)
        #expect(model.canConfirm)
    }

    @Test("A linked-table cycle keeps recursing until it hits the shared recursion limit, not on the first repeat")
    func cycleProtection() {
        // Given — Root ⇄ Child link back to each other, a legitimate loop
        // (e.g. a random encounter table that can roll on itself again)
        // that should stay navigable for a while, not be cut off the moment
        // either table reappears on the path.
        let root = makeRoot()
        let rootId = UUID.fixture1
        let childId = UUID.fixture2
        let childEntry = TableEntryModel.fixture(
            id: .fixture3,
            name: "1",
            content: root.linkController.generateLink(itemId: rootId)
        )
        let child = TableModel(
            id: childId,
            name: "Child",
            entries: [childEntry]
        )
        root.itemController.replace(model: child, isInsert: true)

        let rootEntry = TableEntryModel.fixture(
            id: .fixture4,
            name: "1",
            content: root.linkController.generateLink(itemId: childId)
        )
        let table = TableModel(
            id: rootId,
            name: "Root",
            entries: [rootEntry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: rootId)

        // When — alternate Root ⇄ Child selections until the guard against
        // runaway recursion finally kicks in. Each individual table only
        // recurs on every other level here (Root, Child, Root, Child, ...),
        // so the limit is reached later than in the direct self-referencing
        // case (see `selfReferencingTableRecursesUntilLimit`).
        var occurrence = model.root
        var nextEntry = rootEntry
        var level = 0
        let maxLevelsToTry = TableGenerationController.maxTableRecursionCount * 2 + 2
        while level < maxLevelsToTry {
            level += 1
            root.generationController.select(entryId: nextEntry.id, in: occurrence, model: model)
            if !occurrence.ignoredCycleNames.isEmpty { break }
            guard let child = occurrence.children.first else {
                Issue.record("Expected a nested occurrence or an ignored cycle at level \(level)")
                return
            }
            occurrence = child
            nextEntry = occurrence.tableId == rootId ? rootEntry : childEntry
        }

        // Then — the cycle keeps recursing well past the first repeat...
        #expect(level > TableGenerationController.maxTableRecursionCount)
        // ...but is eventually ignored rather than recursing forever.
        #expect(level <= maxLevelsToTry)
        #expect(occurrence.ignoredCycleNames.count == 1)
        #expect(model.canConfirm)
    }

    @Test("A table linking straight back to itself keeps recursing until the shared recursion limit, not on the first selection")
    func selfReferencingTableRecursesUntilLimit() {
        // Given — Table A has an entry linking back to Table A itself, the
        // exact shape a self-rolling table takes.
        let root = makeRoot()
        let rootId = UUID.fixture1
        let selfEntry = TableEntryModel.fixture(
            id: .fixture3,
            name: "1",
            content: root.linkController.generateLink(itemId: rootId)
        )
        let table = TableModel(id: rootId, name: "Root", entries: [selfEntry])
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: rootId)

        // When — re-selecting the self-link keeps recursing up to (but
        // excluding) the shared limit.
        var occurrence = model.root
        for level in 1..<TableGenerationController.maxTableRecursionCount {
            root.generationController.select(entryId: selfEntry.id, in: occurrence, model: model)
            #expect(occurrence.ignoredCycleNames.isEmpty, "level \(level)")
            guard let child = occurrence.children.first else {
                Issue.record("Expected a nested occurrence at level \(level)")
                return
            }
            occurrence = child
        }

        // Then — one more recursion is where the table would appear a
        // `maxTableRecursionCount`th time, so it's finally ignored.
        root.generationController.select(entryId: selfEntry.id, in: occurrence, model: model)
        #expect(occurrence.children.isEmpty)
        #expect(occurrence.ignoredCycleNames.count == 1)
    }

    @Test("Auto roll ends on a self-linking table", arguments: [1, 2, 3])
    func autoRollOfSelfLinkingTableEnds(links: Int) {
        let root = makeRoot()
        let tableId = UUID.fixture1
        let content = Array(repeating: root.linkController.generateLink(itemId: tableId), count: links).joined(separator: " ")
        let entry = TableEntryModel.fixture(id: .fixture3, name: "1", content: content)
        root.itemController.replace(model: TableModel(id: tableId, name: "Root", entries: [entry]), isInsert: true)
        let model = root.generationController.makeModel(itemId: tableId)

        root.generationController.autoRoll(model: model, donates: false)

        var occurrences = [model.root]
        var all: [TableGenerationOccurrence] = []
        while let next = occurrences.popLast() {
            all.append(next)
            occurrences.append(contentsOf: next.children)
        }
        #expect(model.errorMessage == nil)
        let unresolved = all.filter { !$0.isResolved }
        #expect(unresolved.isEmpty)
        #expect(all.map(\.depth).max() == TableGenerationController.maxTableRecursionCount - 1)
        #expect(model.root.occurrenceCount <= TableGenerationController.maxOccurrenceCount)
        if links == 1 {
            #expect(model.root.occurrenceCount == TableGenerationController.maxTableRecursionCount)
        } else {
            // Two links would give 1023 tables: the limit cuts them off and says which links it left out.
            #expect(model.root.occurrenceCount == TableGenerationController.maxOccurrenceCount)
            #expect(all.contains { !$0.truncatedLinkNames.isEmpty })
        }
    }

    @Test("A returned player DiceResult selects its exact table occurrence")
    func consumesCategorizedPlayerResult() {
        // Given
        let root = makeRoot()
        let first = TableEntryModel.fixture(id: .fixture2, name: "1-3", content: "Mace")
        let second = TableEntryModel.fixture(id: .fixture3, name: "4-6", content: "Sword")
        let table = TableModel(
            id: .fixture1,
            name: "Weapon",
            tableType: .dice,
            entries: [first, second]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)
        root.generationSessionStore.register(model)
        let dice = DiceModel(
            id: .fixture4,
            name: "d6",
            dice: [DieModel(id: .fixture5, die: .six)]
        )
        let diceResult = DiceResultModel(
            diceModel: dice,
            result: .rolled,
            values: "5",
            sum: 5,
            checked: true
        )

        // The occurrence waits for the player's roll (CODE_AUDIT_26 §5.44).
        model.root.isAwaitingPlayerRoll = true

        // When
        let consumed = root.generationSessionStore.consume(
            category: ResultCategory(
                id: model.id,
                childId: model.root.id,
                module: .table
            ),
            diceResult: diceResult
        )

        // Then
        #expect(consumed)
        #expect(model.root.selectedEntryId == second.id)
        #expect(model.root.lastRoll == 5)
        #expect(model.summary?.name == "Weapon")
        #expect(model.summary?.value == "Sword")
    }

    @Test("A roll nobody waits for does not change the generation (CODE_AUDIT_26 §5.44)")
    func unsolicitedRollIsIgnored() {
        // Given
        let root = makeRoot()
        let first = TableEntryModel.fixture(id: .fixture2, name: "1-3", content: "Mace")
        let second = TableEntryModel.fixture(id: .fixture3, name: "4-6", content: "Sword")
        let table = TableModel(id: .fixture1, name: "Weapon", tableType: .dice, entries: [first, second])
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)
        root.generationSessionStore.register(model)
        let dice = DiceModel(id: .fixture4, name: "d6", dice: [DieModel(id: .fixture5, die: .six)])
        let diceResult = DiceResultModel(diceModel: dice, result: .rolled, values: "5", sum: 5, checked: true)

        // When
        let consumed = root.generationSessionStore.consume(
            category: ResultCategory(id: model.id, childId: model.root.id, module: .table),
            diceResult: diceResult,
            senderId: UUID()
        )

        // Then
        #expect(!consumed)
        #expect(model.root.selectedEntryId == nil)
    }

    @Test("A hand-edited outcome overrides the generated summary value")
    func editedOutcomeOverridesGeneratedSummary() {
        // Given
        let root = makeRoot()
        let entry = TableEntryModel.fixture(id: .fixture2, name: "1", content: "Mace")
        let table = TableModel(
            id: .fixture1,
            name: "Weapon",
            entries: [entry]
        )
        root.itemController.replace(model: table, isInsert: true)
        let model = root.generationController.makeModel(itemId: table.id)

        // When
        root.generationController.select(entryId: entry.id, in: model.root, model: model)

        // Then: nothing edited yet, the generated value is used as-is.
        #expect(model.isFullyDecided)
        #expect(model.summary?.value == "Mace")

        // When: the player hand-finalizes the wording.
        model.editedOutcome = "Rusty Mace"

        // Then
        #expect(model.summary?.value == "Rusty Mace")
        // The structured selections stay untouched — only the display
        // value is overridden.
        #expect(model.summary?.selections.map(\.entryId) == [entry.id])
    }

    private func makeRoot() -> TableRootModel {
        TableRootModel.testRoot(
            diceRoot: DiceRootModel.testRoot(),
            pdfRoot: PdfRootModel.testRoot()
        )
    }
}
