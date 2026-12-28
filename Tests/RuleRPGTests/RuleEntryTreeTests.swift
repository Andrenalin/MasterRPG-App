// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import RuleRPG

@Suite("Rule entry tree")
@MainActor
struct RuleEntryTreeTests {
    @Test("Tree nests group children and safely promotes malformed parents")
    func hierarchyProjection() {
        let group = entry(name: "Attributes", kind: .group)
        let childGroup = entry(name: "Body", kind: .group, parentId: group.id)
        let leaf = entry(name: "Base", content: "5", parentId: childGroup.id)
        let orphan = entry(name: "Orphan", parentId: UUID())
        let cycleA = entry(name: "Cycle A", kind: .group)
        let cycleB = entry(name: "Cycle B", kind: .group, parentId: cycleA.id)
        let cycleChild = entry(name: "Cycle Child", parentId: cycleA.id)
        var cyclicA = cycleA
        cyclicA.parentId = cycleB.id

        let tree = RuleEntryTree(entries: [
            group,
            childGroup,
            leaf,
            orphan,
            cyclicA,
            cycleB,
            cycleChild
        ])

        #expect(tree.roots.map(\.id) == [group.id, orphan.id, cycleA.id, cycleB.id])
        #expect(tree.roots[0].children.map(\.id) == [childGroup.id])
        #expect(tree.roots[0].children[0].children.map(\.id) == [leaf.id])
        #expect(tree.roots[2].children.map(\.id) == [cycleChild.id])
    }

    @Test("Parent choices exclude the entry and every descendant")
    func validParentChoices() {
        let root = entry(name: "Root", kind: .group)
        let child = entry(name: "Child", kind: .group, parentId: root.id)
        let grandchild = entry(name: "Grandchild", parentId: child.id)
        let unrelated = entry(name: "Unrelated", kind: .group)
        let entries = [root, child, grandchild, unrelated]

        let rootChoices = RuleEntryTree.validParentGroups(for: root.id, in: entries)
        let childChoices = RuleEntryTree.validParentGroups(for: child.id, in: entries)

        #expect(rootChoices.map(\.id) == [unrelated.id])
        #expect(childChoices.map(\.id) == [root.id, unrelated.id])
        #expect(
            RuleEntryTree.settingParent(
                child.id,
                for: root.id,
                in: entries
            ) == entries
        )
    }

    @Test("Changing a group to a leaf reparents direct children to its parent")
    func groupToLeafIntegrity() {
        let root = entry(name: "Root", kind: .group)
        let group = entry(name: "Body", kind: .group, parentId: root.id)
        let firstChild = entry(name: "Base", content: "5", parentId: group.id)
        let nestedGroup = entry(name: "Derived", kind: .group, parentId: group.id)
        let nestedLeaf = entry(name: "Defense", content: "8", parentId: nestedGroup.id)

        let updated = RuleEntryTree.settingKind(
            .text,
            for: group.id,
            in: [root, group, firstChild, nestedGroup, nestedLeaf]
        )

        #expect(updated.first(where: { $0.id == group.id })?.kind == .text)
        #expect(updated.first(where: { $0.id == firstChild.id })?.parentId == root.id)
        #expect(updated.first(where: { $0.id == nestedGroup.id })?.parentId == root.id)
        #expect(updated.first(where: { $0.id == nestedLeaf.id })?.parentId == nestedGroup.id)
    }

    @Test("Deleting a group removes its complete subtree")
    func groupDeletionIntegrity() {
        let rootLeaf = entry(name: "Introduction")
        let group = entry(name: "Attributes", kind: .group)
        let childGroup = entry(name: "Body", kind: .group, parentId: group.id)
        let leaf = entry(name: "Base", content: "5", parentId: childGroup.id)

        let remaining = RuleEntryTree.removingEntries(
            at: IndexSet(integer: 1),
            from: [rootLeaf, group, childGroup, leaf]
        )

        #expect(remaining == [rootLeaf])
    }

    @Test("Sheet projection uses group rows and retains linked rule sheets")
    func sheetProjection() throws {
        let root = RuleRootModel.testRoot()
        let rootManager = RootManager(anyRoot: root)
        let itemId = UUID()
        let linkedRuleID = UUID()
        let group = entry(name: "Attributes", kind: .group)
        let leaf = entry(name: "Base", content: "5", parentId: group.id)
        let link = root.linkController.generateLink(
            linkNumber: 0,
            itemId: linkedRuleID,
            entryId: nil
        )
        let linkedLeaf = entry(name: "See Also", content: link)

        root.itemController.replace(
            model: RuleModel.fixture(
                id: linkedRuleID,
                name: "Linked Rule",
                entries: [.fixture(name: "Linked Content")]
            ),
            isInsert: true
        )
        root.itemController.replace(
            model: RuleModel.fixture(
                id: itemId,
                name: "Source Rule",
                entries: [group, leaf, linkedLeaf]
            ),
            isInsert: true
        )

        let controller = SheetController(itemController: root.itemController)
        let sheet = controller.sheet(
            root: rootManager,
            itemId: itemId,
            destination: nil,
            level: 0,
            isShown: true,
            moduleDepth: 0,
            isEditor: false
        )
        let groupSheet = try #require(sheet.entries.first)
        let leafSheet = try #require(groupSheet.entries.first)
        let linkedLeafSheet = try #require(sheet.entries.last)
        let linkedRuleSheet = try #require(linkedLeafSheet.entries.first)

        #expect(sheet.entries.map(\.source.entryId) == [group.id, linkedLeaf.id])
        #expect(groupSheet.sheetType == .group)
        #expect(groupSheet.level == 0)
        #expect(leafSheet.source.entryId == leaf.id)
        #expect(leafSheet.sheetType == .item)
        #expect(leafSheet.level == 1)
        #expect(linkedRuleSheet.source.itemId == linkedRuleID)
        #expect(linkedRuleSheet.source.entryId == nil)
        #expect(linkedRuleSheet.level == 1)
        #expect(linkedRuleSheet.isFolded)

        groupSheet.isShown = false
        let item = root.itemController.itemOrEmpty(for: itemId)
        var updatedEntries = item.entries
        let leafIndex = try #require(updatedEntries.firstIndex(where: { $0.id == leaf.id }))
        updatedEntries[leafIndex].content = "6"
        item.entries = updatedEntries

        controller.update(root: rootManager, sheetModel: sheet, isEditor: false)

        let updatedGroupSheet = try #require(sheet.entries.first)
        let updatedLeafSheet = try #require(updatedGroupSheet.entries.first)
        #expect(updatedGroupSheet === groupSheet)
        #expect(!updatedGroupSheet.isShown)
        #expect(updatedLeafSheet.description == "6")
    }

#if !os(tvOS)
    @Test("A section that is a step says what it does in the editor, and follows the step")
    func stepNotes() throws {
        let root = RuleRootModel.testRoot()
        let rootManager = RootManager(anyRoot: root)
        let step = RuleEntryModel(
            id: UUID(), name: "Hit Points", content: "", step: RuleStep(kind: .formula, name: "Hit Points", expression: "Body + 10")
        )
        let text = entry(name: "Introduction", content: "Words")
        let itemId = UUID()
        root.itemController.replace(model: RuleModel.fixture(id: itemId, name: "Creation", entries: [step, text]), isInsert: true)
        let controller = SheetController(itemController: root.itemController)
        func sheet(isEditor: Bool) -> SheetModel {
            controller.sheet(
                root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, moduleDepth: 0,
                isEditor: isEditor
            )
        }

        let editor = sheet(isEditor: true)
        #expect(editor.entries.map { $0.note?.text } == ["Hit Points = Body + 10", nil])
        #expect(sheet(isEditor: false).entries.allSatisfy { $0.note == nil })

        let item = root.itemController.itemOrEmpty(for: itemId)
        var entries = item.entries
        entries[0].step = nil
        item.entries = entries
        controller.update(root: rootManager, sheetModel: editor, isEditor: true)

        #expect(editor.entries.first?.note == nil)
    }
#endif

    private func entry(
        name: String,
        content: String = "",
        kind: RuleEntryKind = .text,
        parentId: UUID? = nil
    ) -> RuleEntryModel {
        var entry = RuleEntryModel(
            id: UUID(),
            name: name,
            content: content,
            kind: kind
        )
        entry.parentId = parentId
        return entry
    }
}
#endif
