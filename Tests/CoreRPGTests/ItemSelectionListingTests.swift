// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

@MainActor
@Suite("Link list of items with entries")
struct ItemSelectionListingTests {
    private let empty = FakeItemModel(name: "Empty")
    private let filled = FakeItemModel(name: "Filled", entries: [FakeEntryModel(id: UUID(), name: "Row", content: "")])

    private func lists(_ item: FakeItemModel, in items: [FakeItemModel], onlyWithEntries: Bool = true) -> Bool {
        ItemSelectionModel(onlyWithEntries: onlyWithEntries).lists(item) { id in items.first { $0.id == id } }
    }

    private func folder(of children: [FakeItemModel]) -> FakeItemModel {
        FakeItemModel(name: "Folder", category: .folder, entries: children.map { .newChild(id: $0.id) })
    }

    @Test("An item is listed when it has an entry")
    func itemsNeedAnEntry() {
        #expect(lists(filled, in: []))
        #expect(!lists(empty, in: []))
        #expect(lists(empty, in: [], onlyWithEntries: false))
    }

    @Test("A folder is listed when an item with entries is somewhere in it")
    func foldersNeedSuchAnItem() {
        let inner = folder(of: [filled])
        let outer = folder(of: [empty, inner])
        let barren = folder(of: [empty])
        let items = [empty, filled, inner, outer, barren]

        #expect(lists(inner, in: items))
        #expect(lists(outer, in: items))
        #expect(!lists(barren, in: items))
        #expect(!lists(folder(of: []), in: items))
    }
}
