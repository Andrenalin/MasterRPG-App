// @copyright André Trettin

import Foundation

public struct BattleRoundParticipantPresentation: Identifiable, Equatable {
    public let combatant: BattleCombatant
    public let rolls: [BattleRollResult]
    public let canReceiveRoll: Bool
    public let isRollRecipient: Bool

    public var id: UUID { combatant.id }
}

public struct BattleRoundCardPresentation: Identifiable, Equatable {
    public let id: UUID
    public let rank: Int
    public let attacker: BattleRoundParticipantPresentation
    public let defenders: [BattleRoundParticipantPresentation]
    public let isActive: Bool
    /// The attacker of this card can become a target of the active attacker.
    /// See `BattleRoundModel.canMarkOpponent(_:)`.
    public let canMarkOpponent: Bool

    /// A fallen attacker's card shrinks to one row (avatar, name, "Mark Alive"):
    /// it never gets a turn, so its values, rolls and targets only take space.
    /// It stays in the list, so the game master can revive it from there.
    public var isCollapsed: Bool { attacker.combatant.isDead }
}

/// Every input `cardPresentations` derives from, snapshotted so it can be
/// compared against the previous access instead of unconditionally rebuilt.
struct CardPresentationsCacheKey: Equatable {
    let combatants: [BattleCombatant]
    let entries: [BattleRoundEntry]
    let activeAttackerId: UUID?
    let isPreparingSurprise: Bool
    let rollRecipientId: UUID?
}

public extension BattleRoundModel {
    /// Produces immutable row inputs in one linear pass. Nested views no longer
    /// repeatedly search the observable combatant and roll collections.
    ///
    /// Memoized against `CardPresentationsCacheKey`: this is read on every
    /// live Battle Round tick by `BattleRoundView` regardless of whether
    /// anything battle-related actually changed, so rebuilding unconditionally
    /// would undermine the very `.equatable()` guard `BattleRoundCard` relies
    /// on to skip re-render work downstream — the guard only helps once
    /// producing the array it compares is itself cheap. The cache itself is
    /// not observed (see `cardPresentationsCache`), so filling it here does
    /// not invalidate the view that is reading it.
    var cardPresentations: [BattleRoundCardPresentation] {
        let activeAttackerId = activeAttackerId
        let isPreparingSurprise = isPreparingSurprise
        let rollRecipientId = masterRollRecipientCombatantId
        let key = CardPresentationsCacheKey(
            combatants: combatants,
            entries: entries,
            activeAttackerId: activeAttackerId,
            isPreparingSurprise: isPreparingSurprise,
            rollRecipientId: rollRecipientId
        )
        if let cache = cardPresentationsCache, cache.key == key {
            return cache.value
        }

        var combatantsById: [UUID: BattleCombatant] = [:]
        combatantsById.reserveCapacity(combatants.count)
        for combatant in combatants {
            combatantsById[combatant.id] = combatant
        }
        let activeEntry = activeEntry

        let value = entries.enumerated().compactMap { index, entry -> BattleRoundCardPresentation? in
            guard let attacker = combatantsById[entry.attackerId] else { return nil }
            let isActive = activeAttackerId == attacker.id
            let rollsByCombatant = Dictionary(grouping: entry.rolls, by: \.combatantId)

            let attackerPresentation = BattleRoundParticipantPresentation(
                combatant: attacker,
                rolls: rollsByCombatant[attacker.id] ?? [],
                canReceiveRoll: !attacker.isPlayer && (isActive || isPreparingSurprise),
                isRollRecipient: rollRecipientId == attacker.id
            )
            let defenderPresentations: [BattleRoundParticipantPresentation] =
                entry.defenderIds.compactMap { defenderId -> BattleRoundParticipantPresentation? in
                    guard let defender = combatantsById[defenderId] else { return nil }
                    return BattleRoundParticipantPresentation(
                        combatant: defender,
                        rolls: rollsByCombatant[defender.id] ?? [],
                        canReceiveRoll: isActive && !defender.isPlayer,
                        isRollRecipient: rollRecipientId == defender.id
                    )
                }

            return BattleRoundCardPresentation(
                id: entry.id,
                rank: index + 1,
                attacker: attackerPresentation,
                defenders: defenderPresentations,
                isActive: isActive,
                canMarkOpponent: Self.canMarkOpponent(attacker, activeEntry: activeEntry)
            )
        }

        cardPresentationsCache = (key, value)
        return value
    }
}

public extension BattleRoundModel {
    /// `cardPresentations` without the pins in `hiddenPinIds`: their cards are
    /// dropped, they leave the target lists of the other cards, and the ranks
    /// count only what is shown, so a gap in the numbering does not give away
    /// a card that is left out. The model keeps every combatant: the turn order
    /// itself is untouched, only this view of it is narrowed.
    func cardPresentations(hidingPins hiddenPinIds: Set<UUID>) -> [BattleRoundCardPresentation] {
        let cards = cardPresentations
        guard !hiddenPinIds.isEmpty else { return cards }
        return cards
            .filter { !hiddenPinIds.contains($0.attacker.combatant.pinId) }
            .enumerated()
            .map { index, card in
                BattleRoundCardPresentation(
                    id: card.id,
                    rank: index + 1,
                    attacker: card.attacker,
                    defenders: card.defenders.filter { !hiddenPinIds.contains($0.combatant.pinId) },
                    isActive: card.isActive,
                    canMarkOpponent: card.canMarkOpponent
                )
            }
    }

    /// The name of the attacker whose turn it is, or `nil` when nobody has the
    /// turn or its pin is in `hiddenPinIds`.
    func activeAttackerName(hidingPins hiddenPinIds: Set<UUID>) -> String? {
        guard let entry = activeEntry,
              let attacker = attacker(for: entry),
              !hiddenPinIds.contains(attacker.pinId) else { return nil }
        return attacker.name
    }
}
