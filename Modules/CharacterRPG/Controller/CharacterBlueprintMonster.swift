// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// A monster of a rulebook on the blueprint of its Rule: a copy of the blueprint Character with the values of the stat
/// block written over it.
enum CharacterBlueprintMonster {
    /// The blueprint the stat blocks of one import are written on.
    struct Blueprint: Equatable {
        var id: UUID
        /// See `matches(of:in:)`.
        var matches: [String: String]
    }

    /// An entry of a blueprint a stat block value can stand in.
    struct Slot: Equatable {
        var name: String
        var isNumber: Bool
    }

    /// The blueprint entry each name of the stat blocks stands for: the one of the same name, else the number entry the name
    /// abbreviates (`KÖR` for `Körper`). The longer abbreviations go first, so `GEI` takes `Geist` and leaves `GE` to
    /// `Geschick`. An abbreviation of two entries stands for none. All names of a book are matched at once, so a stat block
    /// that lacks `GEI` reads `GE` like the others.
    /// - Returns: the name of the blueprint entry by the name of the stat block, both lowercased.
    static func matches(of statNames: [String], in slots: [Slot]) -> [String: String] {
        var free = slots
        var matches: [String: String] = [:]
        func take(_ index: Int, for name: String) {
            let taken = free[index].name.lowercased()
            matches[name] = taken
            free.removeAll { $0.name.lowercased() == taken }
        }
        for name in statNames.map({ $0.lowercased() }) where matches[name] == nil {
            if let index = free.firstIndex(where: { $0.name.lowercased() == name }) { take(index, for: name) }
        }
        let abbreviations = Set(statNames.filter(isAbbreviation).map { $0.lowercased() })
            .sorted { ($1.count, $0) < ($0.count, $1) }
        for name in abbreviations where matches[name] == nil {
            let candidates = free.indices.filter { free[$0].isNumber && free[$0].name.lowercased().hasPrefix(name) }
            guard let first = candidates.first,
                  Set(candidates.map { free[$0].name.lowercased() }).count == 1 else { continue }
            take(first, for: name)
        }
        return matches
    }

    /// Two to four capital letters, as stat blocks write their values.
    private static func isAbbreviation(_ name: String) -> Bool {
        (2...4).contains(name.count) && name.allSatisfy(\.isLetter) && name == name.uppercased()
    }

    /// Writes the entries of a stat block over the copy of a blueprint, `models`: the Character first, then its groups. The
    /// printed value stands instead of what the blueprint holds, a formula too. A value that is no number makes its entry a
    /// text. A value the blueprint has no entry for becomes an entry of the Character.
    @MainActor
    static func fill(_ models: [ValueModel], with entries: [CharacterImportResult.Entry], matches: [String: String]) {
        guard let character = models.first else { return }
        var written = Set<UUID>()
        for stat in entries {
            guard let target = matches[stat.name.lowercased()],
                  let (model, index) = place(of: target, in: models, without: written) else {
                character.entries.append(ValueEntryModel(
                    id: stat.id, name: stat.name, type: EditController.valueType(of: stat.kind), value: stat.value,
                    diceId: stat.diceId
                ))
                continue
            }
            var entry = model.entries[index]
            switch entry.type {
            case .text:
                entry.value = stat.value
            case .number, .decimal:
                entry.type = EditController.valueType(of: stat.kind)
                entry.value = stat.value
            case .selection:
                if stat.value != "0" { entry.value = "I" }
            }
            if let diceId = stat.diceId { entry.diceId = diceId }
            model.entries[index] = entry
            written.insert(entry.id)
        }
    }

    @MainActor
    private static func place(of name: String, in models: [ValueModel], without written: Set<UUID>) -> (ValueModel, Int)? {
        for model in models {
            if let index = model.entries.firstIndex(where: {
                $0.valueId == nil && !written.contains($0.id) && CharacterRootModel.ruleName(of: $0).lowercased() == name
            }) {
                return (model, index)
            }
        }
        return nil
    }
}

#endif
