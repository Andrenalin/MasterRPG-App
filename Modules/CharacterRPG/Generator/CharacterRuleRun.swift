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
        /// The row's own name: what a point pool calls the value.
        var name = ""
        /// The limits of the value in a point pool ("4-8"); `nil` for a row without them.
        var limits: ClosedRange<Int>?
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

    /// The values the run starts from, by name in lower case: those of the Character a level-up raises.
    private let base: [String: String]

    /// - Parameter tables: the rows of each Table by a link to it.
    init(actions: [CharacterRuleAction], tables: [String: [Row]] = [:], base: [String: String] = [:]) {
        self.actions = actions
        self.base = base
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
                // Every level has its own choice of a name.
                let key = "\(action.level)#\(name.lowercased())"
                if let slot = choices[key] {
                    slots[slot].actions.append(index)
                } else {
                    choices[key] = slots.count
                    slots.append(Slot(id: index, actions: [index]))
                }
            case .pick, .spread, .pool, .add:
                slots.append(Slot(id: index, actions: [index]))
            case .take, .set, .formula, .blueprint:
                break
            }
        }
        return slots
    }

    /// The level the run makes: that of its last level-up lines, 1 for creation alone.
    var level: Int {
        actions.map(\.level).max() ?? 1
    }

    /// The actions of a Character of `level`: those of creation, then those of the level-up Rule once for each level above 1.
    static func actions(
        creation: [CharacterRuleAction], levelUp: [CharacterRuleAction], level: Int
    ) -> [CharacterRuleAction] {
        guard level > 1 else { return creation }
        return creation + (2...min(level, CharacterRuleAction.largestLevel)).flatMap { level in
            levelUp.compactMap { action -> CharacterRuleAction? in
                if case .blueprint = action.kind { return nil }
                var action = action
                action.level = level
                return action
            }
        }
    }

    /// The names of a point pool with their limits: the rows of its Table that have them.
    func poolEntries(ofTable link: String) -> [(name: String, limits: ClosedRange<Int>)] {
        var seen = Set<String>()
        return rows(ofTable: link).compactMap { row in
            guard let limits = row.limits, !row.name.isEmpty, seen.insert(row.name.lowercased()).inserted else { return nil }
            return (row.name, limits)
        }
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
            case .spread, .pool, .take, .set, .formula, .blueprint: break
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

    /// A result given by advice: unlocked, so "Roll All" rolls it again like any other.
    mutating func set(_ result: Result, for slotId: Int, using generator: inout some RandomNumberGenerator) {
        results[slotId] = result
        settle(using: &generator)
    }

    /// The points a slot of a spread or pool hands out now, and where each value starts and ends; empty for other slots.
    /// Creation starts every value of a pool at its minimum; a level adds to what is there, up to the maximum.
    func pointLimits(of slot: Slot) -> (total: Int, names: [(name: String, start: Int, maximum: Int)]) {
        guard let first = activeActions(of: slot, values: values).first else { return (0, []) }
        switch actions[first].kind {
        case let .spread(total, names, minimum, maximum):
            return (total, names.map { ($0, minimum, maximum) })
        case let .pool(total, table):
            guard actions[first].level > 1 else {
                return (total, poolEntries(ofTable: table).map { ($0.name, $0.limits.lowerBound, $0.limits.upperBound) })
            }
            let held = evaluated(knowing: [:], upTo: first)
            return (total, poolEntries(ofTable: table).map { entry in
                let has = held[entry.name.lowercased()].flatMap { Int($0) } ?? 0
                return (entry.name, 0, max(0, entry.limits.upperBound - has))
            })
        case .pick, .choose, .add, .take, .set, .formula, .blueprint:
            return (0, [])
        }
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
        case let (.spread(values), .pool(_, table)):
            return Set(values.keys) == Set(poolEntries(ofTable: table).map(\.name))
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

    /// The options the value `name` does not hold yet: a level-up takes something new. All of them when none is new.
    private func new<Item>(_ items: [Item], for name: String, before index: Int, value: (Item) -> String) -> [Item] {
        guard actions[index].level > 1, let held = evaluated(knowing: [:], upTo: index)[name.lowercased()] else { return items }
        let parts = Set(held.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        let fresh = items.filter { !parts.contains(value($0).lowercased()) }
        return fresh.isEmpty ? items : fresh
    }

    private func rolled(slot: Slot, active: [Int], first: Int, using generator: inout some RandomNumberGenerator) -> Result? {
        switch actions[first].kind {
        case let .choose(name, _, _):
            var seen = Set<String>()
            let options = new(offered(by: active).filter { seen.insert($0).inserted }, for: name, before: first) { $0 }
            return .choice(Array(options.shuffled(using: &generator).prefix(count(active: active))))
        case .pool:
            let limits = pointLimits(of: slot)
            var values = Dictionary(limits.names.map { ($0.name, $0.start) }, uniquingKeysWith: { first, _ in first })
            var left = limits.total - values.values.reduce(0, +)
            while left > 0, let name = limits.names.filter({ values[$0.name, default: 0] < $0.maximum }).randomElement(using: &generator)?.name {
                values[name, default: 0] += 1
                left -= 1
            }
            return .spread(values)
        case let .pick(name, table):
            let rows = new(self.rows(ofTable: table), for: name, before: first) { $0.value }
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
        case .take, .set, .formula, .blueprint:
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

    /// Words added to a value: a level-up adds to the list, without repeating.
    private static func appending(_ words: [String], to current: String?) -> String {
        var parts = current?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        for word in words where !parts.contains(where: { $0.lowercased() == word.lowercased() }) { parts.append(word) }
        return parts.joined(separator: ", ")
    }

    private func evaluated(knowing known: [String: String], upTo end: Int? = nil) -> [String: String] {
        var values = base
        var choiceSlots: [Int: Slot] = [:]
        for slot in slots { choiceSlots[slot.id] = slot }
        for index in actions.indices.prefix(end ?? actions.count) {
            let action = actions[index]
            let seen = values.merging(known) { current, _ in current }
            let holds = isMet(action.condition, values: seen)
            switch action.kind {
            case let .choose(name, _, _), let .pick(name, _):
                // The result belongs to the slot, wherever its first line stands. A kept choice whose condition no longer
                // holds gives nothing.
                if let slot = choiceSlots[index], !activeActions(of: slot, values: seen).isEmpty,
                   case let .choice(chosen) = results[slot.id] {
                    values[name.lowercased()] = action.level > 1
                        ? Self.appending(chosen, to: values[name.lowercased()])
                        : chosen.joined(separator: ", ")
                }
            case let .take(name, table):
                guard holds else { continue }
                values[name.lowercased()] = Self.appending(rows(ofTable: table).map(\.value), to: values[name.lowercased()])
            case let .pool(_, table):
                guard holds, case let .spread(spread) = results[index] else { continue }
                for entry in poolEntries(ofTable: table) {
                    let key = entry.name.lowercased()
                    let held = values[key].flatMap { Int($0) } ?? 0
                    // A value already above its row (a level-up of a Character with bonuses) is not cut.
                    values[key] = String(max(held, min(held + (spread[entry.name] ?? 0), entry.limits.upperBound)))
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
        // The level of the run, where the Character has a value for it.
        if level > 1, end == nil {
            for name in ["level", "stufe"] where values[name] != nil { values[name] = String(level) }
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
