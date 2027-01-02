// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// The steps of a Rule being run for one Character: what each choice gave, which are locked, and the values that follow.
/// Pure: the dice are the generator that is passed in.
struct CharacterRuleRun: Equatable {
    /// A line of the preview: one step with a choice, or several plain choices of one value together.
    struct Slot: Equatable, Identifiable {
        /// The key of its first step.
        var id: String
        /// The places of its steps in `items`.
        var actions: [Int]
    }

    /// What a slot gave.
    enum Result: Equatable {
        /// The options that were chosen; one can be in it more than once, for its ranks.
        case choice([String])
        /// The points of each name of a spread, or how often each value was bought with points.
        case spread([String: Int])
        /// The name that got the amount.
        case add(String)
    }

    /// A step as it runs: its own, or a sub-step for one entry its parent chose or took.
    struct Item: Equatable {
        var key: String
        var action: CharacterRuleAction
        /// The entry a sub-step runs for.
        var entry: String?
        /// The pick of `entry` it runs for: the entry's name, numbered from the second time it is taken.
        var pick: String?
        /// The row of the Table or list it was taken from.
        var row: Row?
        /// The key of the item a sub-step belongs to.
        var parent: String?
    }

    /// An option of a choice with what it asks and how often it can still be taken.
    struct Offer: Equatable, Identifiable {
        var name: String
        /// The level of a spell, or the level an entry needs.
        var level: Int?
        var maximumRank: Int?
        /// How often it can still be taken now.
        var copies: Int
        /// What it costs, for a choice that is paid.
        var price: Int?

        var id: String { name.lowercased() }
    }

    /// An entry that is a value of its own: a talent holding its rank, or what a `write` step gives.
    struct EntryValue: Equatable {
        var name: String
        /// The name as a link to its Table or list entry; `nil` for an option that none has.
        var link: String?
        /// The group of the Character by this name holds its new entries.
        var list: String
        /// Its value is words, not a number.
        var isText = false
        /// A `write` step gives it: a new entry is added whatever its value is, also 0.
        var isWritten = false
        /// Its value is calculated from values of the Character ("Zaubern + 1").
        var expression: String?
        /// The die it is rolled with; empty for none.
        var dice = ""
    }

    let actions: [CharacterRuleAction]
    /// The entries of the Tables the steps name, by the id of the Table (see `CharacterRuleTable.key(of:)`).
    private let tables: [String: [Row]]
    /// The entries of each Table that can be taken again for another rank, in lower case.
    private let rankedNames: [String: Set<String>]
    /// The id of the Table each link of the steps names: read once, it is asked for at every step.
    private let tableKeys: [String: String]
    /// The values the run starts from, by name in lower case: those of the Character a level-up raises.
    private let base: [String: String]
    /// The classes and choices the Rule names: what a short form in a Table can stand for.
    private let knownNames: Set<String>
    /// The values that say who the Character is: those the conditions and choices name.
    private let identityNames: Set<String>
    private(set) var results: [String: Result] = [:]
    private(set) var locked: Set<String> = []
    /// Choices that are paid are made without paying for them.
    private(set) var ignoresPrices = false
    /// What the results give, kept after a roll: the screens ask for it once for every row.
    private var settled: Settled?

    private struct Settled: Equatable {
        var values: [String: String]
        var items: [Item]
    }

    /// Sub-steps of sub-steps go this deep.
    private static let maximumDepth = 3
    /// The most values a `spend` step buys at once.
    private static let maximumPurchases = 100

    /// - Parameters:
    ///   - tables: the rows of each Table by a link to it.
    ///   - context: the steps that made the Character a level-up raises: they are not run, but they name its classes.
    init(
        actions: [CharacterRuleAction], tables: [String: [Row]] = [:], base: [String: String] = [:],
        context: [CharacterRuleAction] = []
    ) {
        self.actions = actions
        self.base = base
        let byKey = Dictionary(
            tables.map { (CharacterRuleTable.key(of: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first }
        )
        self.tables = byKey
        rankedNames = byKey.mapValues { rows in
            Set(rows.filter { $0.maximumRank != nil || !$0.requirements.isEmpty }.map { $0.value.lowercased() })
        }
        var names: Set<String> = []
        var identity: Set<String> = []
        var keys: [String: String] = [:]
        func collect(_ actions: [CharacterRuleAction]) {
            for action in actions {
                let step = action.step
                for table in step.tables where keys[table.link] == nil {
                    keys[table.link] = CharacterRuleTable.key(of: table.link)
                }
                for condition in step.conditions + step.tables.compactMap(\.condition) {
                    identity.insert(condition.name.lowercased())
                    names.insert(condition.value.lowercased())
                }
                if step.kind == .choice, step.countFrom.isEmpty, !step.sumsToLevel {
                    identity.insert(step.name.lowercased())
                    names.formUnion(step.options.map { $0.lowercased() })
                    for table in step.tables {
                        let rows = byKey[CharacterRuleTable.key(of: table.link)] ?? []
                        // A Table of classes, not one of talents: short lists only.
                        if rows.count <= 12 { names.formUnion(rows.map { $0.value.lowercased() }) }
                    }
                }
                collect(action.substeps)
            }
        }
        collect(actions)
        collect(context)
        knownNames = names
        identityNames = identity
        tableKeys = keys
    }

    private func tableKey(_ link: String) -> String {
        tableKeys[link] ?? CharacterRuleTable.key(of: link)
    }

    private func rows(ofTable link: String) -> [Row] {
        tables[tableKey(link)] ?? []
    }

    /// Whether the step takes from a list Rule: such a choice writes nothing itself, its sub-steps do.
    func isList(_ step: RuleStep) -> Bool {
        step.tables.contains { rows(ofTable: $0.link).first?.listEntry != nil }
    }

    /// The level the run makes: that of its last level-up steps, 1 for creation alone.
    var level: Int {
        actions.map(\.level).max() ?? 1
    }

    /// The actions of a Character of `level`: those of creation, then those of the level-up Rule once for each level above 1,
    /// each only at the levels its step counts at.
    static func actions(
        creation: [CharacterRuleAction], levelUp: [CharacterRuleAction], level: Int
    ) -> [CharacterRuleAction] {
        let created = creation.compactMap { $0.at(level: 1) }
        guard level > 1 else { return created }
        return created + (2...min(level, CharacterRuleAction.largestLevel)).flatMap { level in
            levelUp.compactMap { action in
                action.step.kind == .blueprint ? nil : action.at(level: level)
            }
        }
    }

    // MARK: - Steps

    /// The steps as they run now, the sub-steps after their parent.
    var items: [Item] {
        settled?.items ?? items(knowing: values)
    }

    private func items(knowing known: [String: String]) -> [Item] {
        var items: [Item] = []
        func append(
            _ action: CharacterRuleAction, key: String, entry: String?, pick: String?, row: Row?, depth: Int, parent: String? = nil
        ) {
            items.append(Item(key: key, action: action, entry: entry, pick: pick, row: row, parent: parent))
            let seen = Self.seen(known, at: action.level)
            guard action.step.kind.givesEntries, !action.substeps.isEmpty, depth < Self.maximumDepth,
                  isMet(action.step.conditions, values: seen, entry: entry) else { return }
            var entries: [String] = []
            if action.step.kind == .take {
                entries = taken(by: action, values: seen)
            } else if case let .choice(chosen) = results[key] {
                var seen: Set<String> = []
                // A list entry chosen twice gets two ranks: its sub-steps run for each pick.
                entries = isList(action.step) ? chosen : chosen.filter { seen.insert($0).inserted }
            }
            let rows = entries.isEmpty ? [] : action.step.tables.flatMap { rows(ofTable: $0.link) }
            var picks: [String: Int] = [:]
            // A Write step records what the pick came to, so it runs last wherever it stands.
            let substeps = Array(action.substeps.enumerated())
            let ordered = substeps.filter { $0.element.step.kind != .write } + substeps.filter { $0.element.step.kind == .write }
            for name in entries {
                let pick = picks[name, default: 0]
                picks[name] = pick + 1
                let id = pick == 0 ? name : "\(name)#\(pick)"
                let row = rows.first { $0.value == name }
                for (number, substep) in ordered {
                    append(
                        substep.scoped(to: name), key: "\(key)/\(id)/\(number)", entry: name, pick: id, row: row,
                        depth: depth + 1, parent: key
                    )
                }
            }
        }
        for (index, action) in actions.enumerated() {
            append(action, key: "\(index)", entry: nil, pick: nil, row: nil, depth: 0)
        }
        return items
    }

    /// Whether a choice of a slot can be offered together with other choices of the same value.
    private static func isPlainChoice(_ action: CharacterRuleAction) -> Bool {
        let step = action.step
        return step.kind == .choice && step.tables.isEmpty && action.substeps.isEmpty && step.countFrom.isEmpty
            && !step.sumsToLevel && !step.isOptional
    }

    private func slots(of items: [Item]) -> [Slot] {
        var slots: [Slot] = []
        var choices: [String: Int] = [:]
        for (index, item) in items.enumerated() {
            let step = item.action.step
            switch step.kind {
            case .choice where Self.isPlainChoice(item.action):
                // Every level has its own choice of a name.
                // Each rank of an entry chooses for itself.
                let key = "\(item.action.level)#\(item.pick ?? "")#\(step.name.lowercased())"
                if let slot = choices[key] {
                    slots[slot].actions.append(index)
                } else {
                    choices[key] = slots.count
                    slots.append(Slot(id: item.key, actions: [index]))
                }
            case .choice, .spread, .pool, .spend:
                slots.append(Slot(id: item.key, actions: [index]))
            case .add where step.options.count > 1:
                slots.append(Slot(id: item.key, actions: [index]))
            case .add, .take, .set, .formula, .blueprint, .group, .listEntry, .write:
                break
            }
        }
        return slots
    }

    /// The slots in the order of the steps. A step that gives no choice has none.
    var slots: [Slot] {
        slots(of: items)
    }

    /// The slots whose condition holds: the ones the preview shows.
    var activeSlots: [Slot] {
        let values = values
        let items = items
        return slots(of: items).filter { !activeActions(of: $0, in: items, values: values).isEmpty }
    }

    /// The first step of a slot.
    func action(of slot: Slot) -> CharacterRuleAction? {
        let items = items
        return slot.actions.first.flatMap { items.indices.contains($0) ? items[$0].action : nil }
    }

    /// The entry the sub-step of a slot runs for.
    func entry(of slot: Slot) -> String? {
        let items = items
        return slot.actions.first.flatMap { items.indices.contains($0) ? items[$0].entry : nil }
    }

    private func activeActions(of slot: Slot, in items: [Item], values: [String: String]) -> [Int] {
        slot.actions.filter { index in
            items.indices.contains(index) && isMet(
                items[index].action.step.conditions, values: Self.seen(values, at: items[index].action.level),
                entry: items[index].entry
            )
        }
    }

    /// The values as a step of `level` sees them: above creation the level is the one the step is run at, not the one the
    /// run ends with.
    private static func seen(_ values: [String: String], at level: Int) -> [String: String] {
        guard level > 1 else { return values }
        var values = values
        for name in CharacterLevelLink.names { values[name] = String(level) }
        return values
    }

    // MARK: - Options

    /// The options a slot offers now: those of its choices that hold, or the names it can add to.
    func options(of slot: Slot) -> [String] {
        offers(of: slot).map(\.name)
    }

    /// The options a slot offers now with their levels and ranks.
    func offers(of slot: Slot) -> [Offer] {
        offers(of: slot, in: items, values: values)
    }

    private func offers(of slot: Slot, in items: [Item], values: [String: String]) -> [Offer] {
        let active = activeActions(of: slot, in: items, values: values)
        guard let first = active.first else { return [] }
        let step = items[first].action.step
        if step.kind == .add {
            return step.options.map { Offer(name: $0, copies: 1) }
        }
        // Without the slot's own result: it is applied at the slot's first step, which may lie before the first one that holds,
        // and the current choice would then count as already held.
        let before = evaluated(items, knowing: [:], upTo: first, without: slot.id)
        var offers: [Offer] = []
        var places: [String: Int] = [:]
        for index in active {
            let action = items[index].action
            let seen = Self.seen(values, at: action.level)
            var found = action.step.options.map { Offer(name: $0, copies: 1) }
            for table in action.step.tables where table.condition.map({ isMet([$0], values: seen, entry: items[index].entry) }) ?? true {
                found += self.offers(rows: rows(ofTable: table.link), level: action.level, values: seen)
            }
            for offer in found {
                if let place = places[offer.id] {
                    offers[place].maximumRank = [offers[place].maximumRank, offer.maximumRank].compactMap { $0 }.max()
                } else {
                    places[offer.id] = offers.count
                    offers.append(offer)
                }
            }
        }
        let held = Self.held(in: before[step.name.lowercased()])
        // A choice that may be left open (a hero class) is made once.
        if step.isOptional, !held.isEmpty { return [] }
        // An entry of a list is known when the Character has a value of its name; its number is the rank when the step
        // writes the rank there.
        let fromList = isList(step)
        let writesRank = active.contains { index in
            items[index].action.substeps.contains { $0.step.kind == .write && $0.step.expression.isEmpty }
        }
        offers = offers.map { offer in
            var offer = offer
            let count: Int
            if fromList {
                let known = before[offer.id] != nil
                count = writesRank ? Self.rank(of: offer.name, in: before, list: step.name) : known ? 1 : 0
            } else {
                count = step.entriesAreValues ? Self.rank(of: offer.name, in: before, list: step.name) : held[offer.id] ?? 0
            }
            offer.copies = max(0, (offer.maximumRank ?? 1) - count)
            return offer
        }
        // Of a paid choice only what the money covers is offered; without a money value nothing is held back.
        if isPaid(step), let money = Self.number(in: before[step.paidFrom.lowercased()]) {
            let prices = self.prices(of: step)
            offers = offers.compactMap { offer in
                guard let price = prices[offer.id], price <= money else { return nil }
                var offer = offer
                offer.price = price
                return offer
            }
        }
        // An entry taken at its highest rank, or already held, is not offered again; when nothing is left, all of them are.
        let fresh = offers.filter { $0.copies > 0 }
        if fresh.isEmpty, step.countFrom.isEmpty, !step.isOptional, !step.entriesAreValues,
           !offers.contains(where: { $0.maximumRank != nil }) {
            return offers.map { offer in
                var offer = offer
                offer.copies = 1
                return offer
            }
        }
        return fresh
    }

    private func isPaid(_ step: RuleStep) -> Bool {
        !ignoresPrices && !step.paidFrom.isEmpty
    }

    /// Some choice costs money.
    var hasPaidChoices: Bool {
        actions.contains { !$0.step.paidFrom.isEmpty }
    }

    /// What each entry of a paid choice costs, by name in lower case; one without a price line cannot be bought.
    private func prices(of step: RuleStep) -> [String: Int] {
        let line = step.priceLine.lowercased()
        var prices: [String: Int] = [:]
        for row in step.tables.flatMap({ rows(ofTable: $0.link) }) {
            guard let price = row.listEntry?.values[line].flatMap(CharacterRuleCalculation.cost) else { continue }
            prices[row.value.lowercased()] = price
        }
        return prices
    }

    /// The rows somebody of these values may take at `level`.
    private func offers(rows: [Row], level: Int, values: [String: String]) -> [Offer] {
        if rows.first?.listEntry != nil { return listOffers(rows: rows, level: level, values: values) }
        var identity: Set<String> = []
        for name in identityNames.union(Self.classNames) {
            identity.formUnion(Self.parts(values[name]).map { $0.withoutLink().lowercased() })
        }
        let candidates = knownNames.union(identity)
        var resolved: [String: String?] = [:]
        func resolve(_ short: String) -> String? {
            if let found = resolved[short] { return found }
            let found = RuleTableText.resolve(short, among: candidates)
            resolved[short] = found
            return found
        }
        // A Table whose classes none of these names is one of another system: its classes are not looked at.
        let isRestricted = rows.contains { row in row.requirements.contains { resolve($0.name) != nil } }
        // Where nearly every row names its classes, one without them lost its line: nobody is offered it.
        let namesAll = isRestricted && rows.count { !$0.requirements.isEmpty } * 5 >= rows.count * 4
        return rows.compactMap { row in
            var offer = Offer(name: row.value, level: row.level, maximumRank: row.maximumRank, copies: 1)
            if namesAll, row.requirements.isEmpty { return nil }
            if isRestricted, !row.requirements.isEmpty {
                let fitting = row.requirements.filter { requirement in
                    resolve(requirement.name).map(identity.contains) == true && requirement.level <= level
                }
                guard !fitting.isEmpty else { return nil }
                offer.level = fitting.map(\.level).min()
                offer.maximumRank = fitting.map(\.maximumRank).max()
            } else if let needed = row.level, needed > level {
                return nil
            }
            return offer
        }
    }

    /// The entries of a list somebody of these values may take at `level`: those with a requirement that matches, and
    /// those without any.
    private func listOffers(rows: [Row], level: Int, values: [String: String]) -> [Offer] {
        rows.compactMap { row in
            let requirements = row.listEntry?.requirements ?? []
            if requirements.isEmpty { return Offer(name: row.value, maximumRank: 1, copies: 1) }
            let fitting = requirements.filter { requirement in
                guard max(1, requirement.level) <= level else { return false }
                let name = requirement.name.trimmingCharacters(in: .whitespaces).lowercased()
                if name.isEmpty { return true }
                return meets(requirement.value, of: name, values: values)
            }
            guard !fitting.isEmpty else { return nil }
            return Offer(
                name: row.value, level: fitting.map { max(1, $0.level) }.min(),
                maximumRank: fitting.map { max(1, $0.rank) }.max(), copies: 1
            )
        }
    }

    /// Whether the value `name` holds `wanted`. A class goes by several names ("Class", "Klasse", "Zauberschule") and a
    /// list made from a Table may keep the Table's short form of it ("KRI"): a condition on a class is met by any value
    /// that says who the Character is.
    private func meets(_ wanted: String, of name: String, values: [String: String]) -> Bool {
        let short = wanted.trimmingCharacters(in: .whitespaces)
        let wanted = short.lowercased()
        func held(_ key: String) -> [String] {
            Self.parts(values[key]).map { $0.withoutLink().lowercased() }
        }
        if held(name).contains(wanted) { return true }
        guard Self.classNames.contains(name) else { return false }
        let candidates = Self.classNames.union(identityNames).flatMap(held)
        if candidates.contains(wanted) { return true }
        // Only what is written as a short form is read as one: "Elf" is no short form of "Elementarist".
        let isShort = short.count <= 4 && (short.hasSuffix(".") || short == short.uppercased())
        return isShort && RuleTableText.resolve(wanted, among: candidates) != nil
    }

    /// The entries a take step adds now: every option and every row of its Tables that the Character may have.
    private func taken(by action: CharacterRuleAction, values: [String: String]) -> [String] {
        var names = action.step.options
        for table in action.step.tables where table.condition.map({ isMet([$0], values: values, entry: nil) }) ?? true {
            names += offers(rows: rows(ofTable: table.link), level: action.level, values: values).map(\.name)
        }
        var seen: Set<String> = []
        return names.filter { seen.insert($0.lowercased()).inserted }
    }

    /// The names a book gives the value that holds the class, in lower case: the classes of a Table are those of a
    /// Character also where no step of the Rule names the value.
    private static let classNames: Set<String> = [
        "klasse", "class", "heldenklasse", "hero class", "zauberschule", "school", "อาชีพ", "คลาสวีรชน"
    ]

    /// How often a value holds each entry: "Schütze II" holds it twice.
    private static func held(in value: String?) -> [String: Int] {
        Dictionary(parts(value).map { part in
            let (name, rank) = ranked(part.withoutLink())
            return (name.lowercased(), rank)
        }, uniquingKeysWith: max)
    }

    /// The rank of an entry that is a value of its own: what that value holds, or what the list of a Rule that kept the
    /// entries together says ("Schütze II"), whichever is higher.
    static func rank(of entry: String, in values: [String: String], list: String) -> Int {
        let value = values[entry.lowercased()]?.trimmingCharacters(in: .whitespaces) ?? ""
        // Words in the value ("yes") say that the Character has the entry.
        let own = value.isEmpty ? 0 : Int(value) ?? RuleTableText.rank(value) ?? 1
        return max(own, held(in: values[list.lowercased()])[entry.lowercased()] ?? 0)
    }

    /// The entries the choices gave that are values of their own, each once, as their choices stand.
    var entryValues: [EntryValue] {
        let values = values
        let items = items
        var found: [EntryValue] = []
        var seen: Set<String> = []
        for slot in slots(of: items) {
            let active = activeActions(of: slot, in: items, values: values)
            guard let first = active.first, items[first].action.step.entriesAreValues,
                  case let .choice(chosen) = results[slot.id] else { continue }
            let list = items[first].action.step.name
            let links = active.flatMap { items[$0].action.step.tables }.flatMap { rows(ofTable: $0.link) }
            for name in chosen where seen.insert(name.lowercased()).inserted {
                found.append(EntryValue(name: name, link: links.first { $0.value == name && $0.link != nil }?.link, list: list))
            }
        }
        for item in items where item.action.step.kind == .write {
            guard let name = item.entry,
                  isMet(item.action.step.conditions, values: Self.seen(values, at: item.action.level), entry: name) else { continue }
            let step = item.action.step
            let calculation = CharacterRuleCalculation.expression(step.expression, lines: item.row?.listEntry?.values ?? [:])
            let written = EntryValue(
                name: name, link: item.row?.link, list: step.name,
                isText: calculation == nil && !step.expression.isEmpty && values[name.lowercased()].flatMap { Int($0) } == nil,
                isWritten: true, expression: calculation, dice: step.dice
            )
            if let place = found.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                found[place] = written
            } else {
                found.append(written)
            }
        }
        return found
    }

    static func parts(_ value: String?) -> [String] {
        value?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } ?? []
    }

    /// The name and rank of an entry of a value: "Schütze II" is ("Schütze", 2).
    static func ranked(_ part: String) -> (name: String, rank: Int) {
        guard let space = part.lastIndex(of: " "),
              let rank = RuleTableText.romanNumerals.firstIndex(of: String(part[part.index(after: space)...])) else { return (part, 1) }
        return (String(part[..<space]), rank + 1)
    }

    /// How many options a slot takes: what its steps that hold now ask for.
    func count(of slot: Slot) -> Int {
        count(of: slot, in: items, values: values)
    }

    private func count(of slot: Slot, in items: [Item], values: [String: String]) -> Int {
        let active = activeActions(of: slot, in: items, values: values)
        guard let first = active.first else { return 0 }
        let step = items[first].action.step
        if !step.countFrom.isEmpty {
            let held = evaluated(items, knowing: [:], upTo: first)[step.countFrom.lowercased()]
            return max(0, min(held.flatMap { Int($0) } ?? 0, RuleStepLines.largestNumber))
        }
        return max(1, active.reduce(1) { max($0, items[$1].action.step.count) })
    }

    /// The levels a choice of spells can add up to; `nil` for other slots.
    func levelBudget(of slot: Slot) -> Int? {
        guard let action = action(of: slot), action.step.sumsToLevel else { return nil }
        return action.level
    }

    /// The points a slot of a spread, pool or purchase hands out now, and where each value starts and ends; empty for other
    /// slots. Creation starts every value of a pool at its minimum; a level adds to what is there, up to the maximum. For a
    /// purchase the numbers are how often a value can be bought.
    func pointLimits(of slot: Slot) -> (total: Int, names: [(name: String, start: Int, maximum: Int)]) {
        pointLimits(of: slot, in: items, values: values)
    }

    private func pointLimits(
        of slot: Slot, in items: [Item], values: [String: String]
    ) -> (total: Int, names: [(name: String, start: Int, maximum: Int)]) {
        guard let first = activeActions(of: slot, in: items, values: values).first else { return (0, []) }
        let action = items[first].action
        let step = action.step
        switch step.kind {
        case .spread:
            return (step.amount, step.options.map { ($0, step.minimum, max(step.minimum, step.maximum)) })
        case .pool:
            let entries = step.tables.flatMap { poolEntries(ofTable: $0.link) }
            guard action.level > 1 else {
                return (step.amount, entries.map { ($0.name, $0.limits.lowerBound, $0.limits.upperBound) })
            }
            let held = evaluated(items, knowing: [:], upTo: first)
            return (step.amount, entries.map { entry in
                let has = held[entry.name.lowercased()].flatMap { Int($0) } ?? 0
                return (entry.name, 0, max(0, entry.limits.upperBound - has))
            })
        case .spend:
            let held = evaluated(items, knowing: [:], upTo: first)
            let points = max(0, held[step.name.lowercased()].flatMap { Int($0) } ?? 0)
            return (points, step.costs.map { cost in
                var times = points / max(1, cost.cost)
                if cost.maximum > 0 {
                    times = min(times, max(0, cost.maximum - (held[cost.name.lowercased()].flatMap { Int($0) } ?? 0)))
                }
                return (cost.name, 0, times)
            })
        case .choice, .take, .add, .set, .formula, .blueprint, .group, .listEntry, .write:
            return (0, [])
        }
    }

    /// What one more of each value costs, for a slot of a purchase.
    func costs(of slot: Slot) -> [RuleStepCost] {
        guard let step = action(of: slot)?.step, step.kind == .spend else { return [] }
        return step.costs
    }

    /// The names of a point pool with their limits: the rows of its Table that have them.
    func poolEntries(ofTable link: String) -> [(name: String, limits: ClosedRange<Int>)] {
        Self.poolEntries(in: rows(ofTable: link))
    }

    static func poolEntries(in rows: [Row]) -> [(name: String, limits: ClosedRange<Int>)] {
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let limits = row.limits, !row.name.isEmpty, seen.insert(row.name.lowercased()).inserted else { return nil }
            return (row.name, limits)
        }
    }

    // MARK: - Roll

    /// Takes over what is locked in `old`, the run before this one: another level or a Rule read again keeps those
    /// choices. A step is found again by what it says, the nth of the same steps as the nth.
    mutating func keepLocks(of old: CharacterRuleRun) {
        ignoresPrices = old.ignoresPrices
        var places: [Int: Int] = [:]
        var taken = Set<Int>()
        for (oldPlace, action) in old.actions.enumerated() {
            guard let place = actions.indices.first(where: {
                !taken.contains($0) && actions[$0].step == action.step && actions[$0].substeps.map(\.step) == action.substeps.map(\.step)
            }) else { continue }
            taken.insert(place)
            places[oldPlace] = place
        }
        // The id of a slot starts with the place of its step.
        for slotId in old.locked {
            var parts = slotId.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard let oldPlace = Int(parts[0]), let place = places[oldPlace] else { continue }
            parts[0] = String(place)
            let newId = parts.joined(separator: "/")
            locked.insert(newId)
            results[newId] = old.results[slotId]
        }
    }

    /// Rolls every slot that is not locked.
    mutating func rollAll(using generator: inout some RandomNumberGenerator) {
        results = results.filter { locked.contains($0.key) }
        settle(using: &generator)
    }

    /// Rolls one slot again. What depends on it follows.
    mutating func roll(_ slotId: String, using generator: inout some RandomNumberGenerator) {
        results[slotId] = nil
        settle(using: &generator)
    }

    /// The user's own choice for a slot; it is kept by "Roll All".
    mutating func change(_ slotId: String, to result: Result, using generator: inout some RandomNumberGenerator) {
        results[slotId] = result
        locked.insert(slotId)
        settle(using: &generator)
    }

    /// A result given by advice: unlocked, so "Roll All" rolls it again like any other.
    mutating func set(_ result: Result, for slotId: String, using generator: inout some RandomNumberGenerator) {
        results[slotId] = result
        settle(using: &generator)
    }

    /// Pays for the paid choices or not. The choices that no longer fit are rolled again.
    mutating func setIgnoresPrices(_ ignores: Bool, using generator: inout some RandomNumberGenerator) {
        guard ignores != ignoresPrices else { return }
        ignoresPrices = ignores
        settle(using: &generator)
    }

    mutating func setLocked(_ isLocked: Bool, slot slotId: String) {
        if isLocked {
            locked.insert(slotId)
        } else {
            locked.remove(slotId)
        }
    }

    /// Rolls the slots that are now active and have no result, or one that no longer fits (the options changed).
    private mutating func settle(using generator: inout some RandomNumberGenerator) {
        settled = nil
        defer {
            let values = values
            settled = Settled(values: values, items: items(knowing: values))
        }
        // A condition may look at a value that is chosen further down, and sub-steps follow what their parent chose: pass
        // over the slots until nothing changes.
        for _ in 0..<8 {
            let before = results
            var known = values
            var items = items(knowing: known)
            var index = 0
            var slots = slots(of: items)
            while index < slots.count {
                let slot = slots[index]
                index += 1
                if activeActions(of: slot, in: items, values: known).isEmpty {
                    // A locked choice is kept for when its condition holds again; it gives no value meanwhile.
                    if !locked.contains(slot.id) { results[slot.id] = nil }
                    continue
                }
                if let result = results[slot.id], fits(result, slot: slot, in: items, values: known) { continue }
                results[slot.id] = rolled(slot: slot, in: items, values: known, using: &generator)
                known = values
                let next = self.items(knowing: known)
                if next != items {
                    items = next
                    slots = self.slots(of: items)
                }
            }
            let ids = Set(slots.map(\.id))
            results = results.filter { ids.contains($0.key) || locked.contains($0.key) }
            if results == before { break }
        }
    }

    private func fits(_ result: Result, slot: Slot, in items: [Item], values: [String: String]) -> Bool {
        guard let first = activeActions(of: slot, in: items, values: values).first else { return false }
        let step = items[first].action.step
        let isLocked = locked.contains(slot.id)
        switch (result, step.kind) {
        case let (.choice(chosen), .choice):
            let offers = offers(of: slot, in: items, values: values)
            var left = Dictionary(offers.map { ($0.name, $0.copies) }, uniquingKeysWith: max)
            for name in chosen {
                guard let copies = left[name], copies > 0 else { return false }
                left[name] = copies - 1
            }
            if isPaid(step), offers.contains(where: { $0.price != nil }) {
                let money = money(of: step, in: slot, items: items, values: values)
                let spent = chosen.reduce(0) { total, name in total + (offers.first { $0.name == name }?.price ?? 0) }
                let count = count(of: slot, in: items, values: values)
                guard spent <= money, chosen.count <= max(1, count) else { return false }
                return isLocked || chosen.count == count
                    || !offers.contains { left[$0.name, default: 0] > 0 && ($0.price ?? 0) <= money - spent }
            }
            if step.sumsToLevel {
                let spent = chosen.reduce(0) { total, name in total + (offers.first { $0.name == name }?.level ?? 1) }
                let budget = items[first].action.level
                guard spent <= budget else { return false }
                return isLocked || !offers.contains { left[$0.name, default: 0] > 0 && ($0.level ?? 1) <= budget - spent }
            }
            let count = count(of: slot, in: items, values: values)
            let available = offers.reduce(0) { $0 + $1.copies }
            if step.isOptional { return chosen.count <= max(1, count) }
            return isLocked ? chosen.count <= count : chosen.count == min(count, available)
        case let (.spread(spread), .spread):
            return Set(spread.keys) == Set(step.options)
        case let (.spread(spread), .pool):
            return Set(spread.keys) == Set(step.tables.flatMap { poolEntries(ofTable: $0.link) }.map(\.name))
        case let (.spread(bought), .spend):
            let limits = pointLimits(of: slot, in: items, values: values)
            let costs = Dictionary(step.costs.map { ($0.name, $0.cost) }, uniquingKeysWith: { first, _ in first })
            let spent = bought.reduce(0) { $0 + (costs[$1.key] ?? 0) * $1.value }
            return spent <= limits.total && bought.allSatisfy { name, times in
                limits.names.contains { $0.name == name && times <= $0.maximum }
            }
        case let (.add(name), .add):
            return step.options.contains(name)
        default:
            return false
        }
    }

    private func rolled(
        slot: Slot, in items: [Item], values: [String: String], using generator: inout some RandomNumberGenerator
    ) -> Result? {
        guard let first = activeActions(of: slot, in: items, values: values).first else { return nil }
        let action = items[first].action
        let step = action.step
        switch step.kind {
        case .choice:
            if step.isOptional { return .choice([]) }
            let offers = offers(of: slot, in: items, values: values)
            // With options of its own beside the Table, a roll on the Table alone would never give one of them.
            if step.tables.count == 1, step.options.isEmpty,
               let weighted = weighted(step.tables[0].link, offers: offers, using: &generator),
               count(of: slot, in: items, values: values) == 1, !step.sumsToLevel {
                return .choice([weighted])
            }
            var pool = offers.flatMap { offer in Array(repeating: offer, count: offer.copies) }
            pool.shuffle(using: &generator)
            if isPaid(step), offers.contains(where: { $0.price != nil }) {
                var money = money(of: step, in: slot, items: items, values: values)
                var chosen: [String] = []
                while chosen.count < count(of: slot, in: items, values: values),
                      let place = pool.firstIndex(where: { ($0.price ?? 0) <= money }) {
                    let offer = pool.remove(at: place)
                    chosen.append(offer.name)
                    money -= offer.price ?? 0
                }
                return .choice(chosen)
            }
            if step.sumsToLevel {
                var budget = action.level
                var chosen: [String] = []
                while let place = pool.firstIndex(where: { ($0.level ?? 1) <= budget }) {
                    let offer = pool.remove(at: place)
                    chosen.append(offer.name)
                    budget -= max(1, offer.level ?? 1)
                }
                return .choice(chosen)
            }
            return .choice(pool.prefix(count(of: slot, in: items, values: values)).map(\.name))
        case .spread:
            var spread = Dictionary(step.options.map { ($0, step.minimum) }, uniquingKeysWith: { first, _ in first })
            var left = step.amount - step.minimum * spread.count
            // One point at a time on a name that can take one more.
            while left > 0, let name = spread.keys.sorted().filter({ spread[$0, default: 0] < step.maximum }).randomElement(using: &generator) {
                spread[name, default: 0] += 1
                left -= 1
            }
            return .spread(spread)
        case .pool:
            let limits = pointLimits(of: slot, in: items, values: values)
            var spread = Dictionary(limits.names.map { ($0.name, $0.start) }, uniquingKeysWith: { first, _ in first })
            var left = limits.total - spread.values.reduce(0, +)
            while left > 0, let name = limits.names.filter({ spread[$0.name, default: 0] < $0.maximum }).randomElement(using: &generator)?.name {
                spread[name, default: 0] += 1
                left -= 1
            }
            return .spread(spread)
        case .spend:
            let limits = pointLimits(of: slot, in: items, values: values)
            var left = limits.total
            var bought: [String: Int] = [:]
            // A value is picked at random; points that do not reach it are saved for a later level.
            for _ in 0..<Self.maximumPurchases {
                let open = limits.names.filter { bought[$0.name, default: 0] < $0.maximum || costs(of: $0.name, in: step) > left }
                guard left > 0, let goal = open.randomElement(using: &generator) else { break }
                let cost = costs(of: goal.name, in: step)
                guard cost <= left, bought[goal.name, default: 0] < goal.maximum else { break }
                bought[goal.name, default: 0] += 1
                left -= cost
            }
            return .spread(bought)
        case .add:
            return step.options.randomElement(using: &generator).map(Result.add)
        case .take, .set, .formula, .blueprint, .group, .listEntry, .write:
            return nil
        }
    }

    /// The money a paid choice can spend: what the steps before it leave.
    private func money(of step: RuleStep, in slot: Slot, items: [Item], values: [String: String]) -> Int {
        guard let first = activeActions(of: slot, in: items, values: values).first else { return 0 }
        let before = evaluated(items, knowing: [:], upTo: first, without: slot.id)
        return Self.number(in: before[step.paidFrom.lowercased()]) ?? 0
    }

    private func costs(of name: String, in step: RuleStep) -> Int {
        max(1, step.costs.first { $0.name == name }?.cost ?? 1)
    }

    /// A roll on a dice Table: an entry with more faces comes up more often; `nil` for a list.
    private func weighted(_ link: String, offers: [Offer], using generator: inout some RandomNumberGenerator) -> String? {
        let offered = Set(offers.filter { $0.copies > 0 }.map(\.name))
        let rows = rows(ofTable: link).filter { offered.contains($0.value) }
        guard rows.contains(where: { $0.weight > 1 }) else { return nil }
        var face = Int.random(in: 0..<rows.reduce(0) { $0 + max(1, $1.weight) }, using: &generator)
        for row in rows {
            face -= max(1, row.weight)
            if face < 0 { return row.value }
        }
        return nil
    }

    // MARK: - Values

    /// The value of each name that is chosen, spread, added to or set, by the name in lower case. Numbers as digits.
    var values: [String: String] {
        if let settled { return settled.values }
        // A condition may name a value that comes later: what the pass before knows stands in for it.
        var values: [String: String] = [:]
        for _ in 0...4 {
            let next = evaluated(items(knowing: values), knowing: values)
            if next == values { break }
            values = next
        }
        return values
    }

    /// What the points of spreads, bonuses and purchases add, by name in lower case. A calculated value gets it on top of
    /// its calculation.
    var additions: [String: Int] {
        let values = values
        let items = items
        var additions: [String: Int] = [:]
        let slots = Dictionary(slots(of: items).map { ($0.actions[0], $0) }, uniquingKeysWith: { first, _ in first })
        for (index, item) in items.enumerated()
        where isMet(item.action.step.conditions, values: Self.seen(values, at: item.action.level), entry: item.entry) {
            let step = item.action.step
            let result = slots[index].flatMap { results[$0.id] }
            switch step.kind {
            case .add:
                var name = step.options.count == 1 ? step.options.first : nil
                if case let .add(chosen) = result { name = chosen }
                if let name { additions[name.lowercased(), default: 0] += step.amount }
            case .spread, .pool, .spend:
                guard case let .spread(spread) = result else { continue }
                for (name, points) in spread { additions[name.lowercased(), default: 0] += points }
            case .choice, .take, .set, .formula, .blueprint, .group, .listEntry, .write:
                break
            }
        }
        return additions
    }

    /// The number a value holds, 0 for none; `nil` when it holds words or a fraction, which stay as they are.
    private static func number(in value: String?) -> Int? {
        let text = value?.trimmingCharacters(in: .whitespaces) ?? ""
        return text.isEmpty ? 0 : Int(text)
    }

    /// `words` added to a value without repeating; an entry taken again gets the next rank.
    private static func appending(_ words: [String], to current: String?, ranked: Set<String>) -> String {
        var parts = Self.parts(current)
        for word in words {
            let key = word.lowercased()
            // An entry may be held as a link ("[Schütze](RPG://…) II").
            if let place = parts.firstIndex(where: { Self.ranked($0.withoutLink()).name.lowercased() == key }) {
                guard ranked.contains(key) else { continue }
                let rank = min(Self.ranked(parts[place].withoutLink()).rank, RuleTableText.romanNumerals.count - 1)
                // A linked entry keeps its link.
                let name = parts[place].withoutLink() == parts[place] ? word : Self.ranked(parts[place]).name
                parts[place] = "\(name) \(RuleTableText.romanNumerals[rank])"
            } else {
                parts.append(word)
            }
        }
        return parts.joined(separator: ", ")
    }

    private func evaluated(
        _ items: [Item], knowing known: [String: String], upTo end: Int? = nil, without excluded: String? = nil
    ) -> [String: String] {
        var values = base
        // The level is the Character's, also where the Rule never says it: a condition can ask for it.
        let level = self.level
        for name in CharacterLevelLink.names where values[name] == nil { values[name] = String(level) }
        let slots = slots(of: items)
        var choiceSlots: [Int: Slot] = [:]
        for slot in slots { choiceSlots[slot.actions[0]] = slot }
        for index in items.indices.prefix(end ?? items.count) {
            let item = items[index]
            let action = item.action
            let step = action.step
            let seen = Self.seen(values.merging(known) { current, _ in current }, at: action.level)
            let holds = isMet(step.conditions, values: seen, entry: item.entry)
            let key = step.name.lowercased()
            let slot = choiceSlots[index]
            switch step.kind {
            case .choice:
                // The result belongs to the slot, wherever its first step stands. A kept choice whose condition no longer
                // holds gives nothing.
                guard let slot, slot.id != excluded, !activeActions(of: slot, in: items, values: seen).isEmpty,
                      case let .choice(chosen) = results[slot.id], !chosen.isEmpty else { continue }
                if isList(step) {
                    // What is written of the entries is for the sub-steps to say.
                } else if step.entriesAreValues {
                    // Each one taken raises the rank its own value holds.
                    for name in chosen {
                        values[name.lowercased()] = String(Self.rank(of: name, in: values, list: step.name) + 1)
                    }
                } else {
                    let ranked = slot.actions.flatMap { items[$0].action.step.tables }.reduce(into: Set<String>()) {
                        $0.formUnion(rankedNames[tableKey($1.link)] ?? [])
                    }
                    values[key] = Self.appending(chosen, to: values[key], ranked: ranked)
                }
                if isPaid(step) {
                    let moneyKey = step.paidFrom.lowercased()
                    if let money = Self.number(in: values[moneyKey]) {
                        let prices = prices(of: step)
                        let spent = chosen.reduce(0) { $0 + (prices[$1.lowercased()] ?? 0) }
                        values[moneyKey] = String(max(0, money - spent))
                    }
                }
                if !step.countFrom.isEmpty {
                    let pointsKey = step.countFrom.lowercased()
                    if let held = Self.number(in: values[pointsKey]) {
                        values[pointsKey] = String(max(0, held - chosen.count))
                    }
                }
            case .take:
                guard holds else { continue }
                values[key] = Self.appending(taken(by: action, values: seen), to: values[key], ranked: [])
            case .pool:
                guard holds, let slot, case let .spread(spread) = results[slot.id] else { continue }
                for entry in step.tables.flatMap({ poolEntries(ofTable: $0.link) }) {
                    let name = entry.name.lowercased()
                    let points = spread[entry.name] ?? 0
                    // Without points only a value nothing was written to yet gets its number.
                    guard points != 0 || values[name] == nil, let held = Self.number(in: values[name]) else { continue }
                    // A value already above its row (a level-up of a Character with bonuses) is not cut.
                    values[name] = String(max(held, min(held + points, entry.limits.upperBound)))
                }
            case .spread:
                guard holds, let slot, case let .spread(spread) = results[slot.id] else { continue }
                for name in step.options {
                    let key = name.lowercased()
                    let points = spread[name] ?? 0
                    guard points != 0 || values[key] == nil, let held = Self.number(in: values[key]) else { continue }
                    values[key] = String(held + points)
                }
            case .spend:
                guard holds, let slot, case let .spread(bought) = results[slot.id],
                      var points = Self.number(in: values[key]) else { continue }
                var hasBought = false
                for cost in step.costs {
                    let times = bought[cost.name] ?? 0
                    let name = cost.name.lowercased()
                    guard times > 0, times * max(1, cost.cost) <= points, let held = Self.number(in: values[name]) else { continue }
                    points -= times * max(1, cost.cost)
                    values[name] = String(held + times)
                    hasBought = true
                }
                if hasBought || values[key] == nil { values[key] = String(points) }
            case .add:
                var name = step.options.count == 1 ? step.options.first : nil
                if let slot, case let .add(chosen) = results[slot.id] { name = chosen }
                guard holds, let name else { continue }
                guard let held = Self.number(in: values[name.lowercased()]) else { continue }
                values[name.lowercased()] = String(SheetNumberLimit.sum(held, step.amount))
            case .set:
                if holds { values[key] = step.expression }
            case .write:
                guard holds, let name = item.entry else { continue }
                if step.expression.isEmpty {
                    // The rank a sub-step before gave it; without one, taking it is the next rank. An entry that is
                    // written is at least at its first.
                    let held = Self.rank(of: name, in: values, list: step.name)
                    let rank = Self.raisesRank(item, in: items) ? held + 1 : held
                    values[name.lowercased()] = String(max(1, rank))
                } else {
                    let lines = item.row?.listEntry?.values ?? [:]
                    values[name.lowercased()] = CharacterRuleCalculation.expression(step.expression, lines: lines)
                        ?? lines[step.expression.lowercased()] ?? ""
                }
            case .formula, .blueprint, .group, .listEntry:
                break
            }
        }
        // The level of the run, whatever a step said.
        if level > 1, end == nil {
            for name in CharacterLevelLink.names { values[name] = String(level) }
        }
        return values
    }

    /// Whether taking an entry raises its rank on its own: its step chooses it, and no other sub-step of that pick
    /// sets or adds to it.
    private static func raisesRank(_ write: Item, in items: [Item]) -> Bool {
        // A `take` step gives the same entries again at every level, which is no new rank.
        guard let parent = write.parent, let name = write.entry,
              items.first(where: { $0.key == parent })?.action.step.kind == .choice else { return false }
        return !items.contains { item in
            guard item.parent == parent, item.pick == write.pick, item.key != write.key else { return false }
            let step = item.action.step
            return switch step.kind {
            case .add, .spread: step.options.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            case .set: step.name.caseInsensitiveCompare(name) == .orderedSame
            default: false
            }
        }
    }

    /// Every condition holds. `equals`: the value has the wanted one among its parts. A book writes one word in two ways: a
    /// short form in a table ("Zauberw.") stands for the whole word, and a plural ("Elfen", "Zwerge") for the singular.
    func isMet(_ conditions: [RuleStepCondition], values: [String: String], entry: String?) -> Bool {
        conditions.allSatisfy { condition in
            let name = condition.name.lowercased()
            let value = values[name] ?? (name == "entry" ? entry : nil)
            // The values of a Character may be links ("[Krieger](RPG://…)"), which stand for their words.
            guard let value = value?.withoutLink() else { return false }
            switch condition.comparison {
            case .atLeast, .atMost:
                guard let number = Int(value), let bound = Int(condition.value) else { return false }
                return condition.comparison == .atLeast ? number >= bound : number <= bound
            case .equals:
                let wanted = condition.value.lowercased()
                return Self.parts(value.lowercased()).contains { part in
                    part == wanted
                        || (part.hasSuffix(".") && wanted.hasPrefix(part.dropLast()))
                        || (wanted.hasSuffix(".") && part.hasPrefix(wanted.dropLast()))
                        || Self.isPlural(part, of: wanted) || Self.isPlural(wanted, of: part)
                }
            }
        }
    }

    private static func isPlural(_ longer: String, of word: String) -> Bool {
        word.count >= 3 && longer.hasPrefix(word) && ["e", "n", "s", "en", "er"].contains(String(longer.dropFirst(word.count)))
    }
}

#endif
