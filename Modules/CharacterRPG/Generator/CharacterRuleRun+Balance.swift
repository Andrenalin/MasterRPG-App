// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// Which values matter for the Character a run makes, read from its Rules: a model's weights alone gave an elf healer no
/// Aura, which every healing spell is cast with.
extension CharacterRuleRun {
    private static let mostTellingBonusValues = 3

    /// The names points are spread on, added to or bought for, in the order of the steps.
    var pointValueNames: [String] {
        var names: [String] = []
        var seen = Set<String>()
        for slot in activeSlots {
            guard let step = action(of: slot)?.step else { continue }
            switch step.kind {
            case .spread, .pool, .spend:
                for entry in pointLimits(of: slot).names where seen.insert(entry.name.lowercased()).inserted {
                    names.append(entry.name)
                }
            case .add:
                for name in step.options where seen.insert(name.lowercased()).inserted { names.append(name) }
            case .choice, .take, .set, .formula, .blueprint, .group, .listEntry, .write:
                break
            }
        }
        return names
    }

    /// How much the chosen race, class and the like care about a value, by its name in lower case. A bonus that comes with a
    /// choice says so, more the fewer values it can go to; so does a formula that adds the value to one that was named.
    /// - Parameter sheet: the entries of the Character, for the formulas.
    func keyScores(sheet: CharacterRuleSheet) -> [String: Int] {
        let values = values
        var scores: [String: Int] = [:]
        for item in items {
            let step = item.action.step
            // A bonus that can go almost anywhere (a human's) says nothing about who the Character is.
            guard step.kind == .add, !step.conditions.isEmpty, (1...Self.mostTellingBonusValues).contains(step.options.count),
                  isMet(step.conditions, values: values, entry: item.entry) else { continue }
            for name in step.options {
                scores[name.lowercased(), default: 0] += 6 / step.options.count
            }
        }
        var partners: [String: Int] = [:]
        for field in sheet.fields {
            guard let expression = field.expression else { continue }
            let terms = CharacterRuleSheet.names(in: expression).map { $0.lowercased() }
            let shared = terms.reduce(0) { $0 + (scores[$1] ?? 0) }
            for term in terms where shared > 0 && scores[term] == nil {
                partners[term, default: 0] += shared / 2
            }
        }
        return scores.merging(partners) { named, _ in named }.filter { $0.value > 0 }
    }

    /// Takes over what `advice` prefers: first the choices, then the points, weighted by what the choices made call for.
    mutating func applyBalanced(
        _ advice: CharacterAdvice, sheet: CharacterRuleSheet, using generator: inout some RandomNumberGenerator
    ) {
        var choices = advice
        choices.weights = [:]
        apply(choices, using: &generator)
        var weighted = CharacterAdvice()
        weighted.weights = balancedWeights(advice.weights, sheet: sheet, using: &generator)
        apply(weighted, using: &generator)
    }

    /// The weights the points are spread by: what matters to the choices gets at least 6 of 10, everything else at most 5,
    /// in the order the model gave or else the dice.
    func balancedWeights(
        _ weights: [String: Int], sheet: CharacterRuleSheet, using generator: inout some RandomNumberGenerator
    ) -> [String: Int] {
        let scores = keyScores(sheet: sheet)
        var balanced: [String: Int] = [:]
        for name in pointValueNames {
            let key = name.lowercased()
            let base = weights[key] ?? Int.random(in: 1...3, using: &generator)
            if let score = scores[key] {
                balanced[key] = min(10, max(base, 5 + score))
            } else {
                balanced[key] = min(base, 5)
            }
        }
        return balanced
    }
}

#endif
