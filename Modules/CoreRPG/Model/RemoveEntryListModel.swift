// @copyright André Trettin

import SwiftUI

@MainActor @Observable
public final class RemoveEntryListModel {
    public init(removeItems: [ItemRowModel] = []) {
        self.removeItems = removeItems
        self.linkTree = []
    }

    public var removeItems: [ItemRowModel] = []
    var linkTree: [RemoveLinkTreeModel] = []

    /// Counts the deletions handed to the removal panel. A panel only clears the list it was
    /// opened for: a second Delete during the first panel's dismissal animation replaced the
    /// list, and the first panel's disappearance then emptied it under the second panel.
    /// See CODE_AUDIT_21 §5.31.
    @ObservationIgnored private(set) var presentation = 0

    /// Hands `items` to the removal panel that is opened next.
    public func present(_ items: [ItemRowModel]) {
        presentation += 1
        removeItems = items
    }

    /// Publishes the link tree that `scan` builds for `items`, unless the scan was cancelled or
    /// the panel moved on to other items meanwhile. A cancelled scan still finished and wrote the
    /// old tree, so the next deletion could show it and skip its own "linked by" warning.
    /// See CODE_AUDIT_31 §3.5.
    func updateLinkTree(for items: [ItemRowModel], scan: @MainActor () async -> [RemoveLinkTreeModel]) async {
        let tree = await scan()
        guard !Task.isCancelled, items == removeItems else { return }
        linkTree = tree
    }

    /// The rows of the removal panel: each item of `removeItems`, followed by the items that
    /// link to it. A link from an item that this delete removes as well, such as a formula in
    /// one of a Character's own groups, is no reason to ask.
    static func linkTree(itemControllable: any ItemControllable, removeItems: [ItemRowModel]) -> [RemoveLinkTreeModel] {
        let linkRegisterController = itemControllable.linkRegisterController
        let owners = removedItemOwners(itemControllable: itemControllable, removeItems: removeItems)

        // Items something staying links to are kept unless the user marks them, so their own
        // links count again, which can keep further items. Repeat until nothing changes.
        var keptIds: Set<UUID> = []
        func links(to item: ItemRowModel) -> [AffectedItemModel] {
            let ignored = owners.filter { $0.value == item.itemId || !keptIds.contains($0.value) }
            return linkRegisterController.used(for: item, ignoringSources: Set(ignored.keys))
        }
        while true {
            let newlyKept = removeItems.filter { !keptIds.contains($0.itemId) && !links(to: $0).isEmpty }
            guard !newlyKept.isEmpty else { break }
            keptIds.formUnion(newlyKept.map(\.itemId))
        }

        var result: [RemoveLinkTreeModel] = []
        for item in removeItems {
            let links = links(to: item)
            result.append(RemoveLinkTreeModel(item: item, link: nil, canRemove: links.isEmpty, counter: links.count))
            result.append(contentsOf: links.map {
                RemoveLinkTreeModel(item: ItemRowModel(itemId: $0.id, typeId: item.typeId), link: $0, canRemove: false, counter: 0)
            })
        }
        return result
    }

    /// Every item a delete of the whole items in `removeItems` takes with it, mapped to the id
    /// of the listed item that takes it: the item itself and its groups, nested ones included.
    private static func removedItemOwners(itemControllable: any ItemControllable, removeItems: [ItemRowModel]) -> [UUID: UUID] {
        var owners: [UUID: UUID] = [:]
        let rootIds = removeItems.filter { $0.entryId == nil }.map(\.itemId)
        for rootId in rootIds {
            owners[rootId] = rootId
        }
        for rootId in rootIds {
            var pending = [rootId]
            while let itemId = pending.popLast() {
                // A folder's entries are its members, which are listed themselves.
                guard let item = itemControllable.itemSync(for: itemId), !item.isFolder else { continue }
                for entry in item.entries {
                    guard let groupId = (entry as? any GroupableEntry)?.groupItemId, owners[groupId] == nil else { continue }
                    owners[groupId] = rootId
                    pending.append(groupId)
                }
            }
        }
        return owners
    }
}

struct RemoveLinkTreeModel: Identifiable {
    var item: ItemRowModel
    var link: AffectedItemModel?
    var canRemove: Bool
    var counter: Int
    
    var id: UUID {
        item.entryId ?? item.itemId
    }
}

public struct AffectedItemModel: Equatable, Hashable, Identifiable, Sendable {
    public init(id: UUID, name: String, entryName: String? = nil, module: NetworkModules) {
        self.id = id
        self.name = name
        self.entryName = entryName
        self.module = module
    }
    
    public let id: UUID
    public let name: String
    public let entryName: String?
    public let module: NetworkModules
    
    var title: String {
        guard let entryName else {
            return name
        }
        return "\(name) --- \(entryName)"
    }
}
