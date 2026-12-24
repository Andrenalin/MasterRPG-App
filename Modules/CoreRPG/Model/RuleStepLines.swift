// @copyright André Trettin

import Foundation

/// The lines that start with ⚙ and held the steps of a Rule in its text before entries had a `RuleStep`. They are only
/// read, once, into typed steps.
///
///     ⚙ pick Volk from [Volk](RPG://…)
///     ⚙ choose 2 Sprache from Elfisch; Zwergisch
///     ⚙ spread 20 on KÖR, AGI, GEI (4-8)
///     ⚙ spread 20 on [Attributes](RPG://…)
///     ⚙ take Equipment from [Basic Kit](RPG://…)
///     ⚙ add 1 to BE, GE, AU if Volk = Elf
///     ⚙ set Stufe = 1
///     ⚙ formula Abwehr = KÖR + HÄ + PA
///     ⚙ blueprint [Vorlage](RPG://…)
public enum RuleStepLines {
    /// What started a line that was an action.
    public static let marker = "⚙"

    /// The largest number a step can ask for. A Rule can be shared and imported: a step must not make the generator count
    /// for minutes or overflow.
    public static let largestNumber = 1_000

    /// Whether `line` is meant as an action, understood or not.
    public static func isActionLine(_ line: some StringProtocol) -> Bool {
        // By scalars: typed as an emoji the sign carries an invisible selector and is another character.
        line.trimmingCharacters(in: .whitespaces).unicodeScalars.starts(with: marker.unicodeScalars)
    }

    /// The text without its action lines: what the Rule says in words.
    public static func words(of text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).filter { !isActionLine($0) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The steps of the lines of `text` that are understood, and the text without them. A line that is not understood stays
    /// in the text, where it can be seen.
    public static func read(_ text: String) -> (words: String, steps: [RuleStep]) {
        var steps: [RuleStep] = []
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
            guard let step = step(line: String(line)) else { return true }
            steps.append(step)
            return false
        }
        guard !steps.isEmpty else { return (text, []) }
        return (kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), steps)
    }

    /// `nil` when the line is no action or cannot be understood.
    public static func step(line: String) -> RuleStep? {
        guard isActionLine(line) else { return nil }
        let after = line.trimmingCharacters(in: .whitespaces).unicodeScalars.dropFirst(marker.unicodeScalars.count)
            .drop { $0 == "\u{FE0F}" }
        var rest = Substring(String(after)).drop(while: \.isWhitespace)
        var conditions: [RuleStepCondition] = []
        if let match = rest.firstMatch(of: #/\s+if\s+([^=]+?)\s*=\s*(.+)$/#) {
            conditions = [RuleStepCondition(name: String(match.1), value: String(match.2).trimmingCharacters(in: .whitespaces))]
            rest = rest[..<match.range.lowerBound]
        }
        let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, var step = step(verb: parts[0].lowercased(), rest: parts[1]) else { return nil }
        step.conditions = conditions
        return step
    }

    public static func clamped(_ number: Int) -> Int {
        min(max(number, -largestNumber), largestNumber)
    }

    private static func step(verb: String, rest: String) -> RuleStep? {
        switch verb {
        case "pick":
            guard let match = rest.wholeMatch(of: #/(.+?)\s+from\s+(\[.+\]\(.+\))/#) else { return nil }
            return RuleStep(kind: .choice, name: String(match.1), tables: [RuleStepTable(link: String(match.2))])
        case "choose":
            guard let match = rest.wholeMatch(of: #/(?:(\d+)\s+)?(.+?)\s+from\s+(.+)/#) else { return nil }
            let options = list(String(match.3))
            guard !options.isEmpty else { return nil }
            let count = match.1.flatMap { Int($0) }.map(clamped) ?? 1
            return RuleStep(kind: .choice, name: String(match.2), options: options, count: count)
        case "spread":
            // A point pool: the values and their limits are the rows of a Table.
            if let pool = rest.wholeMatch(of: #/(\d+)\s+on\s+(\[.+\]\(.+\))/#), let total = Int(pool.1) {
                return RuleStep(kind: .pool, tables: [RuleStepTable(link: String(pool.2))], amount: clamped(total))
            }
            guard let match = rest.wholeMatch(of: #/(\d+)\s+on\s+(.+?)\s*\(\s*(\d+)\s*[-–]\s*(\d+)\s*\)/#),
                  let total = Int(match.1), let minimum = Int(match.3), let maximum = Int(match.4), minimum <= maximum else { return nil }
            let names = list(String(match.2))
            guard !names.isEmpty else { return nil }
            return RuleStep(
                kind: .spread, options: names, amount: clamped(total), minimum: clamped(minimum), maximum: clamped(maximum)
            )
        case "add":
            guard let match = rest.wholeMatch(of: #/([+-]?\d+)\s+to\s+(.+)/#), let amount = Int(match.1) else { return nil }
            let names = list(String(match.2))
            return names.isEmpty ? nil : RuleStep(kind: .add, options: names, amount: clamped(amount))
        case "set", "formula":
            guard let match = rest.wholeMatch(of: #/(.+?)\s*=\s*(.+)/#) else { return nil }
            let value = String(match.2).trimmingCharacters(in: .whitespaces)
            return RuleStep(kind: verb == "set" ? .set : .formula, name: String(match.1), expression: value)
        case "take":
            guard let match = rest.wholeMatch(of: #/(.+?)\s+from\s+(\[.+\]\(.+\))/#) else { return nil }
            return RuleStep(kind: .take, name: String(match.1), tables: [RuleStepTable(link: String(match.2))])
        case "blueprint":
            return RuleStep(kind: .blueprint, expression: rest)
        default:
            return nil
        }
    }

    /// Separated by ";" when there is one (an option may have commas), else by ",".
    public static func list(_ text: String) -> [String] {
        text.split(separator: text.contains(";") ? ";" : ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
