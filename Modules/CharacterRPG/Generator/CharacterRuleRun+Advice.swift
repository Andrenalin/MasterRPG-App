// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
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
        // Choices first: they decide which conditions hold, and with them which points are spread. A choice can bring new
        // sub-steps, so the slots are looked up again after each.
        var done: Set<String> = []
        while let slot = slots.first(where: { !done.contains($0.id) && !locked.contains($0.id) }) {
            done.insert(slot.id)
            guard let action = action(of: slot) else { continue }
            let step = action.step
            switch step.kind {
            case .choice:
                let offers = offers(of: slot)
                let wanted = (advice.choices[step.name.lowercased()] ?? []).compactMap { preferred in
                    offers.first { $0.name.localizedCaseInsensitiveCompare(preferred) == .orderedSame }
                }
                guard !wanted.isEmpty else { continue }
                var chosen: [String] = []
                if let budget = levelBudget(of: slot) {
                    var left = budget
                    for offer in wanted + offers.shuffled(using: &generator) where !chosen.contains(offer.name) {
                        guard (offer.level ?? 1) <= left else { continue }
                        chosen.append(offer.name)
                        left -= max(1, offer.level ?? 1)
                    }
                } else {
                    let available = offers.reduce(0) { $0 + $1.copies }
                    let count = min(count(of: slot), available)
                    chosen = Array(wanted.map(\.name).prefix(count))
                    for offer in offers.shuffled(using: &generator) where chosen.count < count && !chosen.contains(offer.name) {
                        chosen.append(offer.name)
                    }
                }
                set(.choice(chosen), for: slot.id, using: &generator)
            case .add:
                let weighted = step.options.max { advice.weights[$0.lowercased(), default: 0] < advice.weights[$1.lowercased(), default: 0] }
                if let weighted, advice.weights[weighted.lowercased()] != nil {
                    set(.add(weighted), for: slot.id, using: &generator)
                }
            case .spread, .pool, .spend, .take, .set, .formula, .blueprint, .group, .listEntry, .write:
                break
            }
        }
        for slot in slots where !locked.contains(slot.id) {
            guard let kind = action(of: slot)?.step.kind else { continue }
            let limits = pointLimits(of: slot)
            guard !limits.names.isEmpty,
                  limits.names.contains(where: { advice.weights[$0.name.lowercased()] != nil }) else { continue }
            if kind == .spend {
                set(.spread(Self.purchases(limits.total, of: costs(of: slot), limits: limits.names, weights: advice.weights)),
                    for: slot.id, using: &generator)
            } else if kind == .spread || kind == .pool {
                set(.spread(Self.distribute(limits.total, over: limits.names, weights: advice.weights)), for: slot.id, using: &generator)
            }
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

    /// Points spent on the value with the highest weight per point it costs that can still be paid. Deterministic.
    static func purchases(
        _ points: Int, of costs: [RuleStepCost], limits: [(name: String, start: Int, maximum: Int)], weights: [String: Int]
    ) -> [String: Int] {
        var bought: [String: Int] = [:]
        var left = points
        while left > 0 {
            var best: (cost: RuleStepCost, share: Double)?
            for cost in costs where cost.cost <= left {
                let maximum = limits.first { $0.name == cost.name }?.maximum ?? 0
                guard bought[cost.name, default: 0] < maximum else { continue }
                let share = Double(max(1, weights[cost.name.lowercased()] ?? 1)) / Double(max(1, cost.cost))
                    / Double(bought[cost.name, default: 0] + 1)
                if share > (best?.share ?? 0) { best = (cost, share) }
            }
            guard let best else { break }
            bought[best.cost.name, default: 0] += 1
            left -= max(1, best.cost.cost)
        }
        return bought
    }
}

#endif
