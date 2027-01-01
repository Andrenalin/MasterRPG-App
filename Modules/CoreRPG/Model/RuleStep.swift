// @copyright André Trettin

import Foundation

/// One step of creating a Character or of raising its level, as an entry of a Rule holds it: what kind of step it is and its
/// values. The words of the step stay in the entry's text; the Character generator and "Level Up" run these values.
///
/// An entry holds one step. An entry whose step chooses or takes entries can have sub-steps (entries with its id as their
/// `parentId`): they run once for every entry that was chosen or taken, with `{entry}` standing for its name.
public struct RuleStep: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable, Identifiable {
        /// `count` of the options and of the rows of the Tables become the value `name`.
        case choice
        /// Every option and every row of the Tables is added to the value `name`.
        case take
        /// `amount` points over the values `options`, each from `minimum` to `maximum`.
        case spread
        /// `amount` points over the rows of a Table: each row names a value and its limits ("4-8").
        case pool
        /// `amount` is added to one of `options`.
        case add
        /// The value `name` is set to `expression`.
        case set
        /// The value `name` is calculated by `expression` from others.
        case formula
        /// The points of the value `name` buy one more of a value for what it costs.
        case spend
        /// The Character every new Character of the Rule is a copy of: `expression` is the link to it.
        case blueprint
        /// Nothing of its own: its conditions and levels hold for its sub-steps.
        case group
        /// One talent or spell of a list Rule: `requirements` say who may take it. It is not run; a choice takes it.
        case listEntry
        /// A sub-step: the entry it runs for goes into the group `name`, with its rank as its value, or with the line
        /// `expression` of its list entry.
        case write

        public var id: String { rawValue }

        /// Chooses or takes entries, so sub-steps run for each of them.
        public var givesEntries: Bool { self == .choice || self == .take }
    }

    public init(
        kind: Kind, name: String = "", options: [String] = [], tables: [RuleStepTable] = [], count: Int = 1,
        countFrom: String = "", sumsToLevel: Bool = false, isOptional: Bool = false, amount: Int = 0, minimum: Int = 0,
        maximum: Int = 0, expression: String = "", costs: [RuleStepCost] = [], conditions: [RuleStepCondition] = [],
        fromLevel: Int = 0, toLevel: Int = 0, everyLevels: Int = 0, entriesAreValues: Bool = false,
        requirements: [RuleStepRequirement] = [], dice: String = "", paidFrom: String = "", priceLine: String = ""
    ) {
        self.kind = kind
        self.name = name
        self.options = options
        self.tables = tables
        // Bounded here and in decoding: a number of a shared Rule or of a book's text must not make the generator
        // count for minutes or overflow.
        self.count = RuleStepLines.clamped(count)
        self.countFrom = countFrom
        self.sumsToLevel = sumsToLevel
        self.isOptional = isOptional
        self.amount = RuleStepLines.clamped(amount)
        self.minimum = RuleStepLines.clamped(minimum)
        self.maximum = RuleStepLines.clamped(maximum)
        self.expression = expression
        self.costs = costs
        self.conditions = conditions
        self.fromLevel = RuleStepLines.clamped(fromLevel)
        self.toLevel = RuleStepLines.clamped(toLevel)
        self.everyLevels = RuleStepLines.clamped(everyLevels)
        self.entriesAreValues = entriesAreValues
        self.requirements = requirements
        self.dice = dice
        self.paidFrom = paidFrom
        self.priceLine = priceLine
    }

    public var kind: Kind
    /// The value the step is about; for `spend` the value that holds the points.
    public var name: String
    /// The options of a choice or take, the values of a spread or bonus.
    public var options: [String]
    /// The Tables of a choice, take or pool.
    public var tables: [RuleStepTable]
    /// How many a choice takes.
    public var count: Int
    /// The value that says how many a choice takes; each one chosen takes a point of it away (talent points).
    public var countFrom: String
    /// A choice takes entries whose levels add up to at most the Character's level (new spells).
    public var sumsToLevel: Bool
    /// A choice that may be left open (a hero class). It is not offered again once the value has something.
    public var isOptional: Bool
    /// The points of a spread or pool, the amount of a bonus.
    public var amount: Int
    public var minimum: Int
    public var maximum: Int
    /// The value of `set`, the calculation of `formula`, the link of `blueprint`.
    public var expression: String
    /// What the values cost that `spend` buys.
    public var costs: [RuleStepCost]
    /// All of them must hold.
    public var conditions: [RuleStepCondition]
    /// The first level the step counts at; 0 for any.
    public var fromLevel: Int
    /// The last level the step counts at; 0 for any.
    public var toLevel: Int
    /// The step counts every this many levels from `fromLevel`; 0 and 1 for every level.
    public var everyLevels: Int
    /// A choice where each entry taken is a value of its own that holds its rank (talents), not a part of the list `name`.
    public var entriesAreValues: Bool {
        get { valueEntries == true }
        set { valueEntries = newValue ? true : nil }
    }
    /// Stored only when set, so other steps encode as they did before.
    private var valueEntries: Bool?
    /// Who may take the entry of a `listEntry`: any one of them is enough; everybody without one.
    public var requirements: [RuleStepRequirement] {
        get { listRequirements ?? [] }
        set { listRequirements = newValue.isEmpty ? nil : newValue }
    }
    /// Stored only when set, as `valueEntries` is.
    private var listRequirements: [RuleStepRequirement]?
    /// The die the entry a `write` step calculates is rolled with ("D20"); empty for none.
    public var dice: String {
        get { writeDice ?? "" }
        set { writeDice = newValue.isEmpty ? nil : newValue }
    }
    private var writeDice: String?
    /// The money value a `choice` on a list is paid from ("GM"); empty when nothing is paid. Only entries the money covers
    /// are offered, and their price is taken from it.
    public var paidFrom: String {
        get { money ?? "" }
        set { money = newValue.isEmpty ? nil : newValue }
    }
    private var money: String?
    /// The line of a list entry that holds its price ("Preis").
    public var priceLine: String {
        get { price ?? "" }
        set { price = newValue.isEmpty ? nil : newValue }
    }
    private var price: String?

    /// Whether the step counts for a Character that is at, or reaches, `level`.
    public func applies(atLevel level: Int) -> Bool {
        if fromLevel > 0, level < fromLevel { return false }
        if toLevel > 0, level > toLevel { return false }
        if everyLevels > 1, (level - max(fromLevel, 1)) % everyLevels != 0 { return false }
        return true
    }

    private enum CodingKeys: CodingKey {
        case kind, name, options, tables, count, countFrom, sumsToLevel, isOptional, amount, minimum, maximum, expression
        case costs, conditions, fromLevel, toLevel, everyLevels, valueEntries, listRequirements, writeDice, money, price
    }

    /// A missing value is its default, so a step stays readable when values are added.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(Kind.self, forKey: .kind)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        options = try container.decodeIfPresent([String].self, forKey: .options) ?? []
        tables = try container.decodeIfPresent([RuleStepTable].self, forKey: .tables) ?? []
        count = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .count) ?? 1)
        countFrom = try container.decodeIfPresent(String.self, forKey: .countFrom) ?? ""
        sumsToLevel = try container.decodeIfPresent(Bool.self, forKey: .sumsToLevel) ?? false
        isOptional = try container.decodeIfPresent(Bool.self, forKey: .isOptional) ?? false
        amount = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .amount) ?? 0)
        minimum = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .minimum) ?? 0)
        maximum = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .maximum) ?? 0)
        expression = try container.decodeIfPresent(String.self, forKey: .expression) ?? ""
        costs = try container.decodeIfPresent([RuleStepCost].self, forKey: .costs) ?? []
        conditions = try container.decodeIfPresent([RuleStepCondition].self, forKey: .conditions) ?? []
        fromLevel = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .fromLevel) ?? 0)
        toLevel = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .toLevel) ?? 0)
        everyLevels = RuleStepLines.clamped(try container.decodeIfPresent(Int.self, forKey: .everyLevels) ?? 0)
        valueEntries = try container.decodeIfPresent(Bool.self, forKey: .valueEntries)
        listRequirements = try container.decodeIfPresent([RuleStepRequirement].self, forKey: .listRequirements)
        writeDice = try container.decodeIfPresent(String.self, forKey: .writeDice)
        money = try container.decodeIfPresent(String.self, forKey: .money)
        price = try container.decodeIfPresent(String.self, forKey: .price)
    }

    // MARK: - Links

    /// The links the step holds: its Tables and its blueprint.
    public var links: [String] {
        tables.map(\.link) + (kind == .blueprint ? [expression] : [])
    }

    /// The step with every link changed by `change`.
    public func mappingLinks(_ change: (String) -> String) -> RuleStep {
        var step = self
        for index in step.tables.indices {
            step.tables[index].link = change(step.tables[index].link)
        }
        // A value that is set can be a link, such as the row of a Table.
        if step.kind == .blueprint || step.kind == .set { step.expression = change(step.expression) }
        return step
    }
}

/// Who may take a list entry: whoever has `value` in the value `name`, from `level` on, up to `rank`. Without a `name`
/// everybody, with the same level and rank.
public struct RuleStepRequirement: Codable, Equatable, Hashable, Sendable {
    public init(name: String, value: String, level: Int = 1, rank: Int = 1) {
        self.name = name
        self.value = value
        self.level = RuleStepLines.clamped(level)
        self.rank = RuleStepLines.clamped(rank)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name), value: try container.decode(String.self, forKey: .value),
            level: try container.decode(Int.self, forKey: .level), rank: try container.decode(Int.self, forKey: .rank)
        )
    }

    public var name: String
    public var value: String
    public var level: Int
    public var rank: Int
}

/// When a step counts: the value `name` compared with `value`.
public struct RuleStepCondition: Codable, Equatable, Hashable, Sendable {
    public enum Comparison: String, Codable, CaseIterable, Sendable, Identifiable {
        /// The value has `value` among its parts.
        case equals
        /// The value is a number of at least `value`.
        case atLeast
        /// The value is a number of at most `value`.
        case atMost

        public var id: String { rawValue }

        public var sign: String {
            switch self {
            case .equals: "="
            case .atLeast: "≥"
            case .atMost: "≤"
            }
        }
    }

    public init(name: String, comparison: Comparison = .equals, value: String) {
        self.name = name
        self.comparison = comparison
        self.value = value
    }

    public var name: String
    public var comparison: Comparison
    public var value: String
}

/// A Table a step chooses, takes or spreads on, with the case it counts in.
public struct RuleStepTable: Codable, Equatable, Hashable, Sendable {
    public init(link: String, condition: RuleStepCondition? = nil) {
        self.link = link
        self.condition = condition
    }

    /// The link to the Table as Markdown.
    public var link: String
    public var condition: RuleStepCondition?
}

/// What one more of a value costs in a `spend` step.
public struct RuleStepCost: Codable, Equatable, Hashable, Sendable {
    public init(name: String, cost: Int, maximum: Int = 0) {
        self.name = name
        self.cost = RuleStepLines.clamped(cost)
        self.maximum = RuleStepLines.clamped(maximum)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name), cost: try container.decode(Int.self, forKey: .cost),
            maximum: try container.decode(Int.self, forKey: .maximum)
        )
    }

    public var name: String
    public var cost: Int
    /// The value cannot be bought above this; 0 for no limit.
    public var maximum: Int
}
