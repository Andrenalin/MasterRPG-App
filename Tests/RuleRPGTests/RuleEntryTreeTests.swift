// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

#if !os(tvOS)
@testable import CharacterRPG
#endif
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
    @Test("The step list of a Rule view writes into the Rule, a hidden one too, and follows changes made elsewhere")
    func stepList() throws {
        let root = RuleRootModel.testRoot()
        _ = RootManager(anyRoot: root)
        let first = entry(name: "Introduction", content: "Words")
        let second = entry(name: "Attributes")
        let itemId = UUID()
        let rule = RuleModel.fixture(id: itemId, name: "Creation", entries: [first, second])
        rule.displayState = DisplayStateMask.totalHidden.rawValue
        root.itemController.replace(model: rule, isInsert: true)
        let editor = root.stepEditorModel(for: itemId)
        func entries() -> [RuleEntryModel] { root.itemController.itemOrEmpty(for: itemId).entries }

        editor.move(fromOffsets: [1], toOffset: 0)
        #expect(entries().map(\.id) == [second.id, first.id])

        let item = root.itemController.itemOrEmpty(for: itemId)
        var changed = item.entries
        changed[0].name = "Values"
        item.entries = changed
        editor.reload()
        editor.remove(atOffsets: [1])
        #expect(entries().map(\.name) == ["Values"])
    }

    @Test("A step dropped on another takes its place, and a link dropped on a step goes into its words")
    func stepDrop() throws {
        let root = RuleRootModel.testRoot()
        _ = RootManager(anyRoot: root)
        let first = entry(name: "One", content: "Words")
        let second = entry(name: "Two")
        let third = entry(name: "Three")
        let itemId = UUID()
        root.itemController.replace(model: RuleModel.fixture(id: itemId, name: "Creation", entries: [first, second, third]), isInsert: true)
        let editor = root.stepEditorModel(for: itemId)
        func entries() -> [RuleEntryModel] { root.itemController.itemOrEmpty(for: itemId).entries }
        func step(_ id: UUID, of ruleId: UUID = itemId) -> LinkRuleModuleTransferable {
            LinkRuleModuleTransferable(module: .rule, itemId: ruleId, entryId: id, name: "", isMove: true)
        }

        #expect(editor.drop(step(first.id), on: third.id))
        #expect(entries().map(\.name) == ["Two", "Three", "One"])
        #expect(editor.drop(step(first.id), on: second.id))
        #expect(entries().map(\.name) == ["One", "Two", "Three"])
        #expect(!editor.drop(step(first.id, of: UUID()), on: second.id))

        let linked = UUID()
        let link = LinkRuleModuleTransferable(module: .rule, itemId: linked, entryId: nil, name: "Talents", isMove: false)
        #expect(editor.drop(link, on: first.id))
        #expect(entries()[0].content == "Words\n" + link.linkRepresentation)
        let list = RuleStep(kind: .choice, tables: [RuleStepTable(link: link.linkRepresentation)])
        let rows = CharacterCreationRule.Step(id: UUID(), title: "", text: entries()[0].content, step: list)
        #expect(rows.linkedRuleIds == [linked])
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
