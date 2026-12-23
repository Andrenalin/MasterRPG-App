// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// What a model prefers for a Character. It never changes the rules: code takes a preferred option only when the Rules
/// offer it, and spreads points by the weights within their limits.
struct CharacterAdvice: Equatable, Sendable {
    /// How much the Character cares about a value, by its name in lower case; 1 to 10.
    var weights: [String: Int] = [:]
    /// The options preferred for a choice, by the name of its value in lower case.
    var choices: [String: [String]] = [:]
    var name = ""
    var description = ""
    var tags: [String] = []
}

extension CharacterRuleRun {
    /// Gives every slot that is not locked what `advice` prefers, where the Rules allow it. What depends on a choice follows.
    mutating func apply(_ advice: CharacterAdvice, using generator: inout some RandomNumberGenerator) {
        // Choices first: they decide which conditions hold, and with them which points are spread.
        for slot in slots where !locked.contains(slot.id) {
            guard let action = actions.indices.contains(slot.id) ? actions[slot.id] : nil else { continue }
            switch action.kind {
            case let .pick(name, _), let .choose(name, _, _):
                let offered = options(of: slot)
                let wanted = (advice.choices[name.lowercased()] ?? []).compactMap { preferred in
                    offered.first { $0.localizedCaseInsensitiveCompare(preferred) == .orderedSame }
                }
                guard !wanted.isEmpty else { continue }
                let count = min(count(of: slot), offered.count)
                var chosen = Array(wanted.prefix(count))
                for option in offered.shuffled(using: &generator) where chosen.count < count && !chosen.contains(option) {
                    chosen.append(option)
                }
                set(.choice(chosen), for: slot.id, using: &generator)
            case let .add(_, names):
                let weighted = names.max { advice.weights[$0.lowercased(), default: 0] < advice.weights[$1.lowercased(), default: 0] }
                if let weighted, advice.weights[weighted.lowercased()] != nil {
                    set(.add(weighted), for: slot.id, using: &generator)
                }
            case .spread, .pool, .take, .set, .formula, .blueprint:
                break
            }
        }
        for slot in slots where !locked.contains(slot.id) {
            let limits = pointLimits(of: slot)
            guard !limits.names.isEmpty,
                  limits.names.contains(where: { advice.weights[$0.name.lowercased()] != nil }) else { continue }
            set(.spread(Self.distribute(limits.total, over: limits.names, weights: advice.weights)), for: slot.id, using: &generator)
        }
    }

    /// Points handed out one at a time to the value with the highest weight per point it already got: a value twice as
    /// important gets about twice as many. Deterministic, ties go to the value named first.
    static func distribute(
        _ total: Int, over names: [(name: String, start: Int, maximum: Int)], weights: [String: Int]
    ) -> [String: Int] {
        var values = Dictionary(names.map { ($0.name, $0.start) }, uniquingKeysWith: { first, _ in first })
        var given = [String: Int]()
        var left = total - names.map(\.start).reduce(0, +)
        while left > 0 {
            var best: (name: String, share: Double)?
            for entry in names where values[entry.name, default: 0] < entry.maximum {
                let share = Double(max(1, weights[entry.name.lowercased()] ?? 1)) / Double(given[entry.name, default: 0] + 1)
                if share > (best?.share ?? 0) { best = (entry.name, share) }
            }
            guard let best else { break }
            values[best.name, default: 0] += 1
            given[best.name, default: 0] += 1
            left -= 1
        }
        return values
    }
}

#endif
