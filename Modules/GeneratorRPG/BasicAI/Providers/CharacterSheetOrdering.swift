// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation

/// Phase 3: the order of the groups and of the entries in them.
///
/// Without a reference Character the groups come in the order of `CharacterSheetGroupKind`
/// (profile, attributes, battle values, traits, weapons, armor, skills, talents, spells,
/// equipment, currency), groups the sheet named itself after them in the order the sheet has
/// them, and the entries stay in the order the sheet reads. With a reference, its groups come
/// first in its order, each with the entries the reference has in the reference's order and
/// the rest in the sheet's order; the other groups follow as without a reference.
public enum CharacterSheetOrdering {
    public static func ordered(_ grouped: CharacterSheetGrouped, template: CharacterTemplate? = nil) -> [CharacterSheetGroup] {
        let templateSections = template?.sections ?? []
        var groups = grouped.groups.map { group -> CharacterSheetGroup in
            var group = group
            group.pairs = Self.readingOrder(group.pairs, columnwise: group.kind.map(Self.listKinds.contains) ?? false)
            return group
        }
        var result: [CharacterSheetGroup] = []

        for section in templateSections {
            guard let index = groups.firstIndex(where: { $0.fromReference && $0.title == section.title }) else { continue }
            var group = groups.remove(at: index)
            group.pairs = Self.pairs(group.pairs, orderedLike: section.entries.map(\.name))
            result.append(group)
        }

        // A sheet that names its sections keeps them where it has them, after the Character's own entries.
        if groups.contains(where: \.fromSheet) {
            return result + groups.filter { $0.kind == .profile } + groups.filter { $0.kind != .profile }
        }

        let kinds = groups.filter { $0.kind != nil }.sorted { ($0.kind ?? .profile) < ($1.kind ?? .profile) }
        let others = groups.filter { $0.kind == nil }
        return result + kinds + others
    }

    /// The groups that are lists, which a sheet sets in columns (the skills in four columns);
    /// the other groups are grids (three attributes in a row) and are read row by row.
    static let listKinds: Set<CharacterSheetGroupKind> = [.skills, .talents, .spells, .equipment, .weapons, .armor]
    /// A column of a list holds at least this many entries.
    static let minimumListColumnEntries = 2
    /// Left edges closer than this (points) are one column.
    static let columnTolerance: CGFloat = 14

    /// The entries of a group in the order a person reads the sheet, page by page. Entries of a
    /// grid are read row by row, the order the pairs come in. Entries of a list that stands in
    /// two or more columns (a skill list in four columns) are read column by column, top to
    /// bottom. A table's rows, which have no place of their own, stay where they are.
    static func readingOrder(_ pairs: [CharacterSheetPair], columnwise: Bool) -> [CharacterSheetPair] {
        guard columnwise else { return pairs }
        var result = pairs
        for page in Set(pairs.map(\.page)) {
            let slots = result.indices.filter { result[$0].page == page && result[$0].origin != nil }
            let placed = slots.map { result[$0] }
            let columns = Self.columns(of: placed.compactMap(\.origin?.x))
            guard columns.filter({ $0.count >= minimumListColumnEntries }).count >= 2 else { continue }
            let ordered = placed.enumerated().sorted { a, b in
                let columnA = Self.columnIndex(of: a.element.origin?.x ?? 0, in: columns)
                let columnB = Self.columnIndex(of: b.element.origin?.x ?? 0, in: columns)
                if columnA != columnB { return columnA < columnB }
                let yA = a.element.origin?.y ?? 0
                let yB = b.element.origin?.y ?? 0
                return yA != yB ? yA > yB : a.offset < b.offset
            }.map(\.element)
            for (slot, pair) in zip(slots, ordered) { result[slot] = pair }
        }
        return result
    }

    /// The left edges grouped into columns, left to right: each column's edges.
    private static func columns(of edges: [CGFloat]) -> [[CGFloat]] {
        var columns: [[CGFloat]] = []
        for edge in edges.sorted() {
            if let last = columns.last?.last, edge - last <= columnTolerance {
                columns[columns.count - 1].append(edge)
            } else {
                columns.append([edge])
            }
        }
        return columns
    }

    private static func columnIndex(of edge: CGFloat, in columns: [[CGFloat]]) -> Int {
        columns.firstIndex { ($0.first ?? 0) - columnTolerance <= edge && edge <= ($0.last ?? 0) + columnTolerance } ?? 0
    }

    /// `pairs` with those the names list first, in the list's order (a name that repeats takes
    /// the next pair of that name), then the others in their order.
    static func pairs(_ pairs: [CharacterSheetPair], orderedLike names: [String]) -> [CharacterSheetPair] {
        var remaining = pairs
        var result: [CharacterSheetPair] = []
        for name in names {
            let key = CharacterSheetVocabulary.key(of: name)
            if let index = remaining.firstIndex(where: { CharacterSheetVocabulary.key(of: $0.label) == key }) {
                result.append(remaining.remove(at: index))
            }
        }
        return result + remaining
    }
}

#endif
