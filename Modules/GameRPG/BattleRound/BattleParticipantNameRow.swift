// @copyright André Trettin

import MapRPG
import SwiftUI

/// The name line of a battle participant: the name runs to the end of the
/// row, with the alive/dead toggle at its trailing edge. A target of the
/// active attacker also gets "Remove Opponent" before the toggle.
struct BattleParticipantNameRow: View {
    let combatant: BattleCombatant
    let role: BattleRoundParticipantRole
    let toggleDead: @MainActor () -> Void
    var removeOpponent: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(spacing: BattleRoundSpacing.extraTight) {
            BattleParticipantName(name: combatant.name)
            if role == .attacker {
                BattleAttackerStatusIcons(combatant: combatant)
                    .imageScale(.small)
                    .padding(.leading, BattleRoundSpacing.tight)
            }
            Spacer(minLength: BattleRoundSpacing.tight)
            if let removeOpponent {
                BattleOpponentButton(kind: .remove, action: removeOpponent)
            }
            BattleDeadToggleButton(toggle: BattleDeadToggle(isDead: combatant.isDead), action: toggleDead)
        }
    }
}

private struct BattleParticipantName: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption2)
            .lineLimit(1)
            .help(Text(verbatim: name))
    }
}

/// The "Mark Dead" / "Mark Alive" button of a name row and of a collapsed
/// dead attacker's card.
struct BattleDeadToggleButton: View {
    let toggle: BattleDeadToggle
    let action: @MainActor () -> Void

    var body: some View {
        Button(
            toggle.title,
            systemImage: toggle.systemImage,
            action: action
        )
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(toggle.tint)
        .help(Text(toggle.title))
    }
}

#Preview("Participant name row", traits: .mockData) {
    let model = BattleRoundController.preview().model

    if let card = model.cardPresentations.first {
        BattleParticipantNameRow(
            combatant: card.attacker.combatant,
            role: .attacker,
            toggleDead: {}
        )
        .frame(width: 300)
        .padding()
    }
}
