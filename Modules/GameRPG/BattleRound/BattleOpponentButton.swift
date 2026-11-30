// @copyright André Trettin

import SwiftUI

/// Making a combatant a target of the active attacker, or taking it off
/// again. One definition keeps the title and symbol of the card buttons and
/// the context menu the same.
enum BattleOpponentAction {
    /// On an attacker row: the combatant becomes a target.
    case mark
    /// On a defender of the active card: the target is taken off.
    case remove

    var title: String {
        switch self {
        case .mark: String(localized: "Mark as Opponent", bundle: .module)
        case .remove: String(localized: "Remove Opponent", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .mark: "plus.viewfinder"
        // There is no `minus.viewfinder`.
        case .remove: "xmark.viewfinder"
        }
    }
}

/// The icon button of a `BattleOpponentAction`. "Mark as Opponent" sits on
/// the attacker row below the dead toggle and is disabled while it does not
/// apply; "Remove Opponent" sits on each defender of the active card.
struct BattleOpponentButton: View {
    let kind: BattleOpponentAction
    var isEnabled = true
    let action: @MainActor () -> Void

    var body: some View {
        Button(kind.title, systemImage: kind.systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(isEnabled ? BattleRoundPalette.defender : BattleRoundPalette.inactive)
            .disabled(!isEnabled)
            .help(Text(kind.title))
    }
}

#Preview("Opponent buttons") {
    HStack {
        BattleOpponentButton(kind: .mark, action: {})
        BattleOpponentButton(kind: .mark, isEnabled: false, action: {})
        BattleOpponentButton(kind: .remove, action: {})
    }
    .padding()
}
