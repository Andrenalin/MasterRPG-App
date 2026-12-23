// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The actions of a creation Rule being run for one Character: what each gave, which are locked, and the values that
/// follow. Pure: the dice are the generator that is passed in.
struct CharacterRuleRun: Equatable {
    /// An entry of a Table an action picks from.
    struct Row: Equatable, Sendable {
        var value: String
        /// How many faces of the die lead to it; 1 for a list.
        var weight: Int = 1
    }

    /// A line of the preview: one action, or the `choose` lines of one name together.
    struct Slot: Equatable, Identifiable {
        /// The place of its first action.
        var id: Int
        var actions: [Int]
    }

    /// What a slot gave.
    enum Result: Equatable {
        /// The options that were picked or chosen.
        case choice([String])
        /// The value of each name of a spread.
        case spread([String: Int])
        /// The name that got the amount.
        case add(String)
    }

    let actions: [CharacterRuleAction]
    /// The entries of the Tables the `pick` actions name, by the id of the Table (see `CharacterRuleTable.key(of:)`).
    private let tables: [String: [Row]]
    private(set) var results: [Int: Result] = [:]
    private(set) var locked: Set<Int> = []

    /// - Parameter tables: the rows of each Table by a link to it.
    init(actions: [CharacterRuleAction], tables: [String: [Row]] = [:]) {
        self.actions = actions
        self.tables = Dictionary(
            tables.map { (CharacterRuleTable.key(of: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first }
        )
    }

    private func rows(ofTable link: String) -> [Row] {
        tables[CharacterRuleTable.key(of: link)] ?? []
    }

    /// The slots in the order of the actions. A `set`, a `formula` and the blueprint give no choice and have none.
    var slots: [Slot] {
        var slots: [Slot] = []
        var choices: [String: Int] = [:]
        for (index, action) in actions.enumerated() {
            switch action.kind {
            case let .choose(name, _, _):
                if let slot = choices[name.lowercased()] {
                    slots[slot].actions.append(index)
                } else {
                    choices[name.lowercased()] = slots.count
                    slots.append(Slot(id: index, actions: [index]))
                }
            case .pick, .spread, .add:
                slots.append(Slot(id: index, actions: [index]))
            case .set, .formula, .blueprint:
                break
            }
        }
        return slots
    }

    /// The slots whose condition holds: the ones the preview shows.
    var activeSlots: [Slot] {
        let values = values
        return slots.filter { !activeActions(of: $0, values: values).isEmpty }
    }

    /// The options a slot offers now: those of its `choose` lines that hold, the rows of its table, or the names it can add to.
    func options(of slot: Slot) -> [String] {
        let values = values
        var options: [String] = []
        for index in activeActions(of: slot, values: values) {
            switch actions[index].kind {
            case let .choose(_, _, more): options += more
            case let .pick(_, table): options += rows(ofTable: table).map(\.value)
            case let .add(_, names): options += names
            case .spread, .set, .formula, .blueprint: break
            }
        }
        var seen = Set<String>()
        return options.filter { seen.insert($0).inserted }
    }

    /// How many options a slot takes: what its lines that hold now ask for.
    func count(of slot: Slot) -> Int {
        count(active: activeActions(of: slot, values: values))
    }

    private func count(active: [Int]) -> Int {
        active.reduce(1) { count, index in
            if case let .choose(_, more, _) = actions[index].kind { max(count, more) } else { count }
        }
    }

    // MARK: - Roll

    /// Rolls every slot that is not locked.
    mutating func rollAll(using generator: inout some RandomNumberGenerator) {
        results = results.filter { locked.contains($0.key) }
        settle(using: &generator)
    }

    /// Rolls one slot again. What depends on it follows.
    mutating func roll(_ slotId: Int, using generator: inout some RandomNumberGenerator) {
        results[slotId] = nil
        settle(using: &generator)
    }

    /// The user's own choice for a slot; it is kept by "Roll All".
    mutating func change(_ slotId: Int, to result: Result, using generator: inout some RandomNumberGenerator) {
        results[slotId] = result
        locked.insert(slotId)
        settle(using: &generator)
    }

    mutating func setLocked(_ isLocked: Bool, slot slotId: Int) {
        if isLocked {
            locked.insert(slotId)
        } else {
            locked.remove(slotId)
        }
    }

    /// Rolls the slots that are now active and have no result, or one that no longer fits (the options changed).
    private mutating func settle(using generator: inout some RandomNumberGenerator) {
        // A condition may look at a value that is chosen further down: pass over the slots until nothing changes.
        for _ in 0...slots.count {
            let before = results
            for slot in slots {
                let active = activeActions(of: slot, values: values)
                guard let first = active.first else {
                    // A locked choice is kept for when its condition holds again; it gives no value meanwhile.
                    if !locked.contains(slot.id) { results[slot.id] = nil }
                    continue
                }
                if let result = results[slot.id], fits(result, slot: slot, active: active) { continue }
                results[slot.id] = rolled(slot: slot, active: active, first: first, using: &generator)
            }
            if results == before { break }
        }
    }

    private func fits(_ result: Result, slot: Slot, active: [Int]) -> Bool {
        switch (result, actions[active[0]].kind) {
        case let (.choice(chosen), .choose), let (.choice(chosen), .pick):
            let offered = Set(offered(by: active))
            return !chosen.isEmpty && chosen.count == min(count(active: active), offered.count) && chosen.allSatisfy(offered.contains)
        case let (.spread(values), .spread(_, names, _, _)):
            return Set(values.keys) == Set(names)
        case let (.add(name), .add(_, names)):
            return names.contains(name)
        default:
            return false
        }
    }

    private func offered(by active: [Int]) -> [String] {
        active.flatMap { index -> [String] in
            switch actions[index].kind {
            case let .choose(_, _, options): options
            case let .pick(_, table): rows(ofTable: table).map(\.value)
            default: []
            }
        }
    }

    private func rolled(slot: Slot, active: [Int], first: Int, using generator: inout some RandomNumberGenerator) -> Result? {
        switch actions[first].kind {
        case .choose:
            var seen = Set<String>()
            let options = offered(by: active).filter { seen.insert($0).inserted }
            return .choice(Array(options.shuffled(using: &generator).prefix(count(active: active))))
        case let .pick(_, table):
            let rows = self.rows(ofTable: table)
            let faces = rows.reduce(0) { $0 + max(1, $1.weight) }
            guard faces > 0 else { return nil }
            var face = Int.random(in: 0..<faces, using: &generator)
            for row in rows {
                face -= max(1, row.weight)
                if face < 0 { return .choice([row.value]) }
            }
            return nil
        case let .spread(total, names, minimum, maximum):
            var values = Dictionary(names.map { ($0, minimum) }, uniquingKeysWith: { first, _ in first })
            var left = total - minimum * values.count
            // One point at a time on a name that can take one more.
            while left > 0, let name = values.keys.sorted().filter({ values[$0, default: 0] < maximum }).randomElement(using: &generator) {
                values[name, default: 0] += 1
                left -= 1
            }
            return .spread(values)
        case let .add(_, names):
            return names.randomElement(using: &generator).map(Result.add)
        case .set, .formula, .blueprint:
            return nil
        }
    }

    // MARK: - Values

    /// The value of each name that is chosen, spread, added to or set, by the name in lower case. Numbers as digits.
    var values: [String: String] {
        // A condition may name a value that comes later: what the pass before knows stands in for it.
        var values: [String: String] = [:]
        for _ in 0...min(actions.count, 4) {
            let next = evaluated(knowing: values)
            if next == values { break }
            values = next
        }
        return values
    }

    private func evaluated(knowing known: [String: String]) -> [String: String] {
        var values: [String: String] = [:]
        var choiceSlots: [Int: Slot] = [:]
        for slot in slots { choiceSlots[slot.id] = slot }
        for index in actions.indices {
            let action = actions[index]
            let seen = values.merging(known) { current, _ in current }
            let holds = isMet(action.condition, values: seen)
            switch action.kind {
            case let .choose(name, _, _), let .pick(name, _):
                // The result belongs to the slot, wherever its first line stands. A kept choice whose condition no longer
                // holds gives nothing.
                if let slot = choiceSlots[index], !activeActions(of: slot, values: seen).isEmpty,
                   case let .choice(chosen) = results[slot.id] {
                    values[name.lowercased()] = chosen.joined(separator: ", ")
                }
            case let .spread(_, names, _, _):
                guard holds, case let .spread(spread) = results[index] else { continue }
                for name in names {
                    values[name.lowercased()] = String((values[name.lowercased()].flatMap { Int($0) } ?? 0) + (spread[name] ?? 0))
                }
            case let .add(amount, _):
                guard holds, case let .add(name) = results[index] else { continue }
                // Words (a chosen talent) are no number to add to: they stay.
                let current = values[name.lowercased()]
                guard current == nil || current.flatMap({ Int($0) }) != nil else { continue }
                values[name.lowercased()] = String((current.flatMap { Int($0) } ?? 0) + amount)
            case let .set(name, value):
                if holds { values[name.lowercased()] = value }
            case .formula, .blueprint:
                break
            }
        }
        return values
    }

    private func activeActions(of slot: Slot, values: [String: String]) -> [Int] {
        slot.actions.filter { isMet(actions[$0].condition, values: values) }
    }

    /// The value has the wanted one among its parts. A book writes one word in two ways: a short form in a table
    /// ("Zauberw.") stands for the whole word, and a plural ("Elfen", "Zwerge") for the singular.
    private func isMet(_ condition: CharacterRuleAction.Condition?, values: [String: String]) -> Bool {
        guard let condition else { return true }
        guard let value = values[condition.name.lowercased()] else { return false }
        let wanted = condition.value.lowercased()
        return value.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.contains { part in
            part == wanted
                || (part.hasSuffix(".") && wanted.hasPrefix(part.dropLast()))
                || (wanted.hasSuffix(".") && part.hasPrefix(wanted.dropLast()))
                || Self.isPlural(part, of: wanted) || Self.isPlural(wanted, of: part)
        }
    }

    private static func isPlural(_ longer: String, of word: String) -> Bool {
        word.count >= 3 && longer.hasPrefix(word) && ["e", "n", "s", "en", "er"].contains(String(longer.dropFirst(word.count)))
    }
}

#endif
