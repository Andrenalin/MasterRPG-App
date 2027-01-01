// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

extension RuleStep {
    /// A short name of a step from its values, for an entry a read or a migration makes.
    public var title: String {
        switch kind {
        case .choice, .take, .set, .formula: name
        case .spread: "\(amount): \(options.formatted(.list(type: .and)))"
        case .pool: "\(amount): \(tables.map { LinkBuilder.labels(in: $0.link) }.formatted(.list(type: .and)))"
        case .add: "\(amount.formatted(.number.sign(strategy: .always()))) \(options.formatted(.list(type: .and)))"
        case .spend: name
        case .blueprint: LinkBuilder.labels(in: expression)
        case .write: name
        case .group, .listEntry: ""
        }
    }

    /// What the step does, in one line, with its conditions and levels.
    public var summary: String {
        var parts = [action]
        for condition in conditions {
            parts.append(String(localized: "if \(condition.name) \(condition.comparison.sign) \(condition.value)", bundle: .module))
        }
        if let levels = levelSummary { parts.append(levels) }
        return parts.joined(separator: ", ")
    }

    private var action: String {
        let tableNames = tables.map { LinkBuilder.labels(in: $0.link) }
        let sources = (tableNames + options).formatted(.list(type: .and))
        switch kind {
        case .choice:
            if !countFrom.isEmpty {
                return String(localized: "Choose \(name) for each point of \(countFrom) from \(sources)", bundle: .module)
            }
            if sumsToLevel {
                return String(localized: "Choose \(name) up to the level from \(sources)", bundle: .module)
            }
            return String(localized: "Choose \(count) \(name) from \(sources)", bundle: .module)
        case .take:
            return String(localized: "Take all of \(sources) as \(name)", bundle: .module)
        case .spread:
            return String(localized: "Spread \(amount) points on \(options.formatted(.list(type: .and))) (\(minimum) to \(maximum))", bundle: .module)
        case .pool:
            return String(localized: "Spread \(amount) points on \(sources)", bundle: .module)
        case .add:
            return title
        case .set:
            return "\(name) = \(expression.withoutLink())"
        case .formula:
            return "\(name) = \(expression)"
        case .spend:
            let costList = costs.map { "\($0.name) \($0.cost)" }.formatted(.list(type: .and))
            return String(localized: "Spend \(name): \(costList)", bundle: .module)
        case .blueprint:
            return String(localized: "Blueprint \(LinkBuilder.labels(in: expression))", bundle: .module)
        case .group:
            return String(localized: "Sub-steps only", bundle: .module)
        case .listEntry:
            if requirements.isEmpty { return String(localized: "Anyone can take it", bundle: .module) }
            return requirements.map(\.summary).joined(separator: "; ")
        case .write:
            if expression.isEmpty { return String(localized: "Write into \(name) with its rank", bundle: .module) }
            return String(localized: "Write into \(name) with \(expression)", bundle: .module)
        }
    }

    private var levelSummary: String? {
        if everyLevels > 1 {
            return String(localized: "every \(everyLevels) levels from level \(max(fromLevel, 1))", bundle: .module)
        }
        if fromLevel > 0, toLevel > 0 {
            return String(localized: "levels \(fromLevel) to \(toLevel)", bundle: .module)
        }
        if fromLevel > 0 {
            return String(localized: "from level \(fromLevel)", bundle: .module)
        }
        if toLevel > 0 {
            return String(localized: "up to level \(toLevel)", bundle: .module)
        }
        return nil
    }
}

extension RuleStepRequirement {
    /// "Klasse = Krieger, level 4, rank 3".
    public var summary: String {
        var parts: [String] = []
        if !name.isEmpty { parts.append("\(name) = \(value)") }
        parts.append(String(localized: "level \(max(1, level))", bundle: .module))
        if rank > 1 { parts.append(String(localized: "rank \(rank)", bundle: .module)) }
        return parts.joined(separator: ", ")
    }
}

extension RuleStep.Kind {
    public var displayName: LocalizedStringResource {
        switch self {
        case .choice: LocalizedStringResource("Choice", bundle: .module)
        case .take: LocalizedStringResource("Take All", bundle: .module)
        case .spread: LocalizedStringResource("Spread Points", bundle: .module)
        case .pool: LocalizedStringResource("Point Pool from a Table", bundle: .module)
        case .add: LocalizedStringResource("Bonus", bundle: .module)
        case .set: LocalizedStringResource("Set a Value", bundle: .module)
        case .formula: LocalizedStringResource("Formula", bundle: .module)
        case .spend: LocalizedStringResource("Spend Points", bundle: .module)
        case .blueprint: LocalizedStringResource("Blueprint Character", bundle: .module)
        case .group: LocalizedStringResource("Group of Steps", bundle: .module)
        case .listEntry: LocalizedStringResource("List Entry", bundle: .module)
        case .write: LocalizedStringResource("Write Entry", bundle: .module)
        }
    }

    public var systemImage: String {
        switch self {
        case .choice: "checklist"
        case .take: "square.stack.3d.down.right"
        case .spread: "chart.bar"
        case .pool: "tablecells"
        case .add: "plus.circle"
        case .set: "equal.circle"
        case .formula: "function"
        case .spend: "cart"
        case .blueprint: "person.crop.square"
        case .group: "folder"
        case .listEntry: "list.star"
        case .write: "square.and.pencil"
        }
    }
}

#endif
