// @copyright André Trettin

import CoreRPG
import Foundation

// MARK: - A Character's values stay its own
// A formula reads only values of its own Character, its groups included. Adding a value link and
// moving a value to another Character are the two edits that could break this.

extension EditController {
    /// The Character `itemId` belongs to: itself, or for a group the one that holds it.
    /// `nil` when there is no such item.
    @MainActor private func characterId(of itemId: UUID) -> UUID? {
        var current = itemController.itemSync(for: itemId)
        var visited: Set<UUID> = []
        while let item = current, visited.insert(item.id).inserted,
              let groupId = item.groupId, let owner = itemController.itemSync(for: groupId) {
            current = owner
        }
        return current?.id
    }

    /// Whether an entry of `readerId` may read a value of `sourceId`. A link to an item that
    /// does not exist reads no other Character's value.
    @MainActor func canReadValue(of sourceId: UUID, in readerId: UUID) -> Bool {
        guard let source = characterId(of: sourceId) else { return true }
        return source == characterId(of: readerId)
    }

    /// A move to another Character is refused when it would leave a value link between the two:
    /// an entry that stays reads a moved value, or a moved entry reads a value that stays.
    /// A group moves with everything in it.
    @MainActor public func canMoveEntry(itemId: UUID, entryId: UUID, into targetId: UUID) -> Bool {
        guard let source = characterId(of: itemId), let target = characterId(of: targetId), source != target,
              let entry = itemController.itemSync(for: itemId)?.entries.first(where: { $0.id == entryId }) else { return true }
        let moved = [entry] + (entry.valueId.map { entries(in: $0) } ?? [])
        let movedIds = Set(moved.map(\.id))

        let stayingReadsMoved = entries(in: source)
            .filter { !movedIds.contains($0.id) }
            .flatMap { valueLinks(of: $0) }
            .contains { movedIds.contains($0.entryId) }
        let movedReadsStaying = moved
            .flatMap { valueLinks(of: $0) }
            .contains { !movedIds.contains($0.entryId) && !canReadValue(of: $0.itemId, in: targetId) }
        return !stayingReadsMoved && !movedReadsStaying
    }

    /// The entries of `itemId` and of all groups below it.
    @MainActor private func entries(in itemId: UUID) -> [ValueEntryModel] {
        var result: [ValueEntryModel] = []
        var pending = [itemId]
        var visited: Set<UUID> = []
        while let id = pending.popLast() {
            guard visited.insert(id).inserted, let item = itemController.itemSync(for: id) else { continue }
            result.append(contentsOf: item.entries)
            pending.append(contentsOf: item.entries.compactMap(\.valueId))
        }
        return result
    }

    /// The values `entry` links to, in its name and its value.
    @MainActor private func valueLinks(of entry: ValueEntryModel) -> [(itemId: UUID, entryId: UUID)] {
        (LinkReplaceController.links(for: entry.name) + LinkReplaceController.links(for: entry.value)).compactMap { link in
            guard link.module == .value, let entryId = link.entryId else { return nil }
            return (link.itemId, entryId)
        }
    }
}
