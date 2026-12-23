// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// One action of creating a Character, written as a line of a creation Rule so the game master can read and change it.
///
///     ⚙ pick Volk from [Volk](RPG://…)
///     ⚙ choose Klasse from Krieger; Späher; Zauberwirker
///     ⚙ choose 2 Sprache from Elfisch; Zwergisch
///     ⚙ spread 20 on KÖR, AGI, GEI (4-8)
///     ⚙ spread 20 on [Attributes](RPG://…)          a Table: each row a value and its limits "4-8"
///     ⚙ take Equipment from [Basic Kit](RPG://…)
///     ⚙ add 1 to BE, GE, AU if Volk = Elf
///     ⚙ set Stufe = 1
///     ⚙ formula Abwehr = KÖR + HÄ + PA
///     ⚙ blueprint [Vorlage](RPG://…)
///
/// The words are English, the names are those of the book. `add` gives the amount to one of its names.
struct CharacterRuleAction: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// An entry of a Table (a link) becomes the value `name`.
        case pick(name: String, table: String)
        /// `count` of the options become the value `name`. Lines with the same name offer their options together.
        case choose(name: String, count: Int, options: [String])
        case spread(total: Int, names: [String], minimum: Int, maximum: Int)
        /// `amount` is added to one of `names`.
        case add(amount: Int, names: [String])
        case set(name: String, value: String)
        /// A value the Character calculates from others.
        case formula(name: String, expression: String)
        /// `total` points spread over the rows of a Table (a link): each row names a value and its limits ("4-8").
        case pool(total: Int, table: String)
        /// Every entry of a Table (a link) is added to the value `name`.
        case take(name: String, table: String)
        /// The Character every new Character of this Rule is a copy of (a link).
        case blueprint(link: String)
    }

    /// Only when the value `name` is `value`.
    struct Condition: Equatable, Sendable {
        var name: String
        var value: String
    }

    var kind: Kind
    var condition: Condition?
    /// The level the action is applied at: 1 for creation, higher for the lines of a level-up Rule. Not part of the line.
    var level = 1

    init(_ kind: Kind, if condition: Condition? = nil) {
        self.kind = kind
        self.condition = condition
    }

    /// The values a line with a choice is about, to name it to VoiceOver.
    var slotName: String {
        switch kind {
        case let .pick(name, _), let .choose(name, _, _), let .set(name, _), let .formula(name, _), let .take(name, _): name
        case let .spread(_, names, _, _), let .add(_, names): names.formatted(.list(type: .and))
        case let .pool(_, table): LinkBuilder.labels(in: table)
        case .blueprint: ""
        }
    }

    /// What starts a line that is an action.
    static let marker = "⚙"

    /// Whether `line` is meant as an action, understood or not.
    static func isActionLine(_ line: some StringProtocol) -> Bool {
        // By scalars: typed as an emoji the sign carries an invisible selector and is another character.
        line.trimmingCharacters(in: .whitespaces).unicodeScalars.starts(with: marker.unicodeScalars)
    }

    /// The text without its action lines: what the Rule says in words.
    static func words(of text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).filter { !isActionLine($0) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The actions of the lines of `text` that are understood.
    static func actions(in text: String) -> [CharacterRuleAction] {
        text.split(separator: "\n").compactMap { CharacterRuleAction(line: String($0)) }
    }

    /// `nil` when the line is no action or cannot be understood.
    init?(line: String) {
        guard Self.isActionLine(line) else { return nil }
        let after = line.trimmingCharacters(in: .whitespaces).unicodeScalars.dropFirst(Self.marker.unicodeScalars.count)
            .drop { $0 == "\u{FE0F}" }
        var rest = Substring(String(after)).drop(while: \.isWhitespace)
        var condition: Condition?
        if let match = rest.firstMatch(of: #/\s+if\s+([^=]+?)\s*=\s*(.+)$/#) {
            condition = Condition(name: String(match.1), value: String(match.2).trimmingCharacters(in: .whitespaces))
            rest = rest[..<match.range.lowerBound]
        }
        let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = Self.kind(of: parts[0].lowercased(), parts[1]) else { return nil }
        self.init(kind, if: condition)
    }

    /// The largest number a line can ask for. A Rule can be shared and imported: a line must not make the generator count
    /// for minutes or overflow.
    static let largestNumber = 1_000
    /// The highest level a Character is made with.
    static let largestLevel = 30

    private static func clamped(_ number: Int) -> Int {
        min(max(number, -largestNumber), largestNumber)
    }

    private static func kind(of verb: String, _ rest: String) -> Kind? {
        switch verb {
        case "pick":
            guard let match = rest.wholeMatch(of: #/(.+?)\s+from\s+(\[.+\]\(.+\))/#) else { return nil }
            return .pick(name: String(match.1), table: String(match.2))
        case "choose":
            guard let match = rest.wholeMatch(of: #/(?:(\d+)\s+)?(.+?)\s+from\s+(.+)/#) else { return nil }
            let options = list(String(match.3))
            guard !options.isEmpty else { return nil }
            return .choose(name: String(match.2), count: match.1.flatMap { Int($0) }.map(clamped) ?? 1, options: options)
        case "spread":
            // A point pool: the values and their limits are the rows of a Table.
            if let pool = rest.wholeMatch(of: #/(\d+)\s+on\s+(\[.+\]\(.+\))/#), let total = Int(pool.1) {
                return .pool(total: clamped(total), table: String(pool.2))
            }
            guard let match = rest.wholeMatch(of: #/(\d+)\s+on\s+(.+?)\s*\(\s*(\d+)\s*[-–]\s*(\d+)\s*\)/#),
                  let total = Int(match.1), let minimum = Int(match.3), let maximum = Int(match.4), minimum <= maximum else { return nil }
            let names = list(String(match.2))
            return names.isEmpty ? nil : .spread(total: clamped(total), names: names, minimum: clamped(minimum), maximum: clamped(maximum))
        case "add":
            guard let match = rest.wholeMatch(of: #/([+-]?\d+)\s+to\s+(.+)/#), let amount = Int(match.1) else { return nil }
            let names = list(String(match.2))
            return names.isEmpty ? nil : .add(amount: clamped(amount), names: names)
        case "set", "formula":
            guard let match = rest.wholeMatch(of: #/(.+?)\s*=\s*(.+)/#) else { return nil }
            let name = String(match.1)
            let value = String(match.2).trimmingCharacters(in: .whitespaces)
            return verb == "set" ? .set(name: name, value: value) : .formula(name: name, expression: value)
        case "take":
            guard let match = rest.wholeMatch(of: #/(.+?)\s+from\s+(\[.+\]\(.+\))/#) else { return nil }
            return .take(name: String(match.1), table: String(match.2))
        case "blueprint":
            return .blueprint(link: rest)
        default:
            return nil
        }
    }

    /// Separated by ";" when there is one (an option may have commas), else by ",".
    private static func list(_ text: String) -> [String] {
        text.split(separator: text.contains(";") ? ";" : ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The action as a line of a Rule.
    var line: String {
        let words = switch kind {
        case let .pick(name, table): "pick \(name) from \(table)"
        case let .choose(name, count, options):
            "choose \(count > 1 ? "\(count) " : "")\(name) from \(options.joined(separator: "; "))"
        case let .spread(total, names, minimum, maximum):
            "spread \(total) on \(names.joined(separator: ", ")) (\(minimum)-\(maximum))"
        case let .add(amount, names): "add \(amount) to \(names.joined(separator: ", "))"
        case let .set(name, value): "set \(name) = \(value)"
        case let .formula(name, expression): "formula \(name) = \(expression)"
        case let .pool(total, table): "spread \(total) on \(table)"
        case let .take(name, table): "take \(name) from \(table)"
        case let .blueprint(link): "blueprint \(link)"
        }
        let condition = condition.map { " if \($0.name) = \($0.value)" } ?? ""
        return "\(Self.marker) \(words)\(condition)"
    }
}

#endif
