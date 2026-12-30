// @copyright André Trettin

import Foundation
import Observation
import SwiftUI

@MainActor @Observable
public final class BattleRoundSettingsModel: Sendable {
    /// Without `defaults` the settings live in memory only, as a test root's do.
    public init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        initiativeNames = defaults?.stringArray(forKey: Keys.initiativeNames) ?? ["Ini"]
        hitPointsNames = defaults?.stringArray(forKey: Keys.hitPointsNames) ?? ["HP"]
        if let defaults, defaults.object(forKey: Keys.initiativeOrder) != nil {
            initiativeOrder = BattleInitiativeOrder(
                rawValue: defaults.integer(forKey: Keys.initiativeOrder)
            ) ?? .descending
        } else {
            initiativeOrder = .descending
        }
        hidesHiddenAttackers = defaults?.bool(forKey: Keys.hidesHiddenAttackers) ?? false
    }

    /// Whether the Battle Round leaves out the attackers whose pins are hidden
    /// from the players. A display choice of the game master's own screen,
    /// kept across launches: the pins themselves are never changed by it, so
    /// a pin that is revealed later shows up and one that is hidden later
    /// drops out by itself.
    public var hidesHiddenAttackers: Bool {
        didSet {
            defaults?.set(hidesHiddenAttackers, forKey: Keys.hidesHiddenAttackers)
        }
    }

    /// The host of the running game plays along (a Solo Game): hidden pins are left out whatever `hidesHiddenAttackers`
    /// says. Set with the game, never stored. See CODE_AUDIT_32 §5.15.
    public var isHostPlaying = false

    /// Name aliases matched when auto-detecting a Character's initiative
    /// value at battle start, e.g. `["Ini", "Initiative"]`.
    public var initiativeNames: [String] {
        didSet {
            defaults?.set(initiativeNames, forKey: Keys.initiativeNames)
        }
    }

    /// Name aliases matched when auto-detecting a Character's hit-points
    /// value at battle start, e.g. `["HP", "HitPoints"]`.
    public var hitPointsNames: [String] {
        didSet {
            defaults?.set(hitPointsNames, forKey: Keys.hitPointsNames)
        }
    }

    /// The game master's initiative order, kept across launches. This is the
    /// one stored choice: `GameController.setBattleInitiativeOrder` writes it
    /// and re-sorts the turn list, and every new battle starts from it.
    public internal(set) var initiativeOrder: BattleInitiativeOrder {
        didSet {
            defaults?.set(initiativeOrder.rawValue, forKey: Keys.initiativeOrder)
        }
    }

    public func names(for kind: BattleValueKind) -> [String] {
        switch kind {
        case .initiative: initiativeNames
        case .hitPoints: hitPointsNames
        }
    }

    /// Adds a trimmed alias, skipping empty or case-insensitive duplicates.
    @discardableResult
    public func addName(_ name: String, for kind: BattleValueKind) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !names(for: kind).contains(where: { $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return false
        }
        switch kind {
        case .initiative: initiativeNames.append(trimmed)
        case .hitPoints: hitPointsNames.append(trimmed)
        }
        return true
    }

    public func removeName(_ name: String, for kind: BattleValueKind) {
        switch kind {
        case .initiative: initiativeNames.removeAll { $0 == name }
        case .hitPoints: hitPointsNames.removeAll { $0 == name }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults?

    private enum Keys {
        static let initiativeNames = "battleRound.initiativeNames"
        static let hitPointsNames = "battleRound.hitPointsNames"
        static let initiativeOrder = "battleRound.initiativeOrder"
        static let hidesHiddenAttackers = "battleRound.hidesHiddenAttackers"
    }
}
