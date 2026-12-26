// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import GeneratorRPG

/// What an iCloud merge and a Duplicate make of a Generator.
@Suite("Generator merge and duplicate")
@MainActor
struct GeneratorModelMergeTests {
    private func model(_ id: UUID, category: ItemListCategory, members: [ChildEntryModel]) -> GeneratorModel {
        GeneratorModel(id: id, name: "Base", category: category, displayState: 0, entries: members)
    }

    @Test("A folder keeps the members both sides added")
    func folderMembersAreUnited() async throws {
        let id = UUID()
        let shared = ChildEntryModel.newChild(id: UUID()), mine = ChildEntryModel.newChild(id: UUID()), theirs = ChildEntryModel.newChild(id: UUID())
        let local = model(id, category: .folder, members: [shared, mine])
        try await Task.sleep(for: .milliseconds(10))
        let remote = model(id, category: .folder, members: [shared, theirs])

        let merged = local.merge(remote)

        #expect(Set(merged.entries.map(\.childId)) == [shared.childId, mine.childId, theirs.childId])
    }

    @Test("Outside folders the later edit of each property wins")
    func laterEditsWin() async throws {
        let id = UUID()
        let old = ChildEntryModel.newChild(id: UUID()), new = ChildEntryModel.newChild(id: UUID())
        let local = model(id, category: .item, members: [old])
        let remote = model(id, category: .item, members: [old])
        try await Task.sleep(for: .milliseconds(10))
        remote.name = "Renamed there"
        remote.entries = [new]
        local.description = "Written here"

        let merged = local.merge(remote)

        #expect(merged.id == id)
        #expect(merged.name == "Renamed there")
        #expect(merged.description == "Written here")
        #expect(merged.entries.map(\.childId) == [new.childId])
    }

    @Test("A copy has its own ids, stands outside any folder and keeps the content")
    func duplicate() {
        let original = GeneratorModel(
            id: UUID(), name: "Names", description: "d", tags: ["t"], displayState: 1,
            entries: [ChildEntryModel.newChild(id: UUID())], parentId: UUID(), referenceId: UUID()
        )

        let copy = original.duplicate()

        #expect(copy.id != original.id)
        #expect(copy.name != original.name)
        #expect(copy.name.hasPrefix("Names "))
        #expect(copy.parentId == nil)
        #expect(copy.description == "d")
        #expect(copy.tags == ["t"])
        #expect(copy.referenceId == original.referenceId)
        #expect(copy.genType == original.genType)
        #expect(copy.entries.map(\.childId) == original.entries.map(\.childId))
        #expect(copy.entries.map(\.id) != original.entries.map(\.id))
    }
}
#endif
