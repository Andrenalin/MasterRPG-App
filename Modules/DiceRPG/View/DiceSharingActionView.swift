// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The share of a dice row in the dice list and the link window. Standard sharing sends the dice
/// reference, which does nothing for dice, so this offers what `DiceInline` offers instead: the
/// game master gets the roll, focus, share to a player or to all and reset menu; a player focuses
/// the dice and rolls them.
struct DiceSharingActionView: View, Equatable {
    let itemId: UUID

    @Environment(DiceRootModel.self) private var root
    @Environment(AppGameStateModel.self) private var appGameStateModel
    @Environment(\.networkActions) private var networkActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if appGameStateModel.isGameRunning {
            if appGameStateModel.gameModus == .player {
                playerRollButton
            } else {
                masterMenu
            }
        }
    }

    private var masterMenu: some View {
        MenuTV {
            DiceGameMenuContent(itemId: itemId, resultCategory: nil, onRoll: rollAndShare)
        } label: {
            Label { Text("Share", bundle: .module) } icon: { Image(systemName: "square.and.arrow.up") }
        }
#if !os(tvOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .selectedRoundButton(title: String(localized: "Share", bundle: .module), module: .dice, isSelected: false)
#endif
    }

    /// Like the player's button of `DiceInline`: focuses the dice, then rolls and shares them.
    private var playerRollButton: some View {
        Button {
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.gameController.gameModel.focusItemIds <=> [itemId]
            }
            rollAndShare()
        } label: {
            Label { Text("Roll", bundle: .module) } icon: { Image(systemName: root.itemController.config.module.icon) }
        }
        .selectedRoundButton(title: String(localized: "Roll", bundle: .module), module: .dice, isSelected: false)
    }

    private func rollAndShare() {
        withAnimation(Animation.default.reduced(if: reduceMotion)) {
            root.rollAndShare(diceId: itemId, networkActions: networkActions, resultCategory: nil)
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.itemId == rhs.itemId
    }
}

#Preview(traits: .mockData) {
    DiceSharingActionView(itemId: MockData.previewId)
        .padding()
        .environment(AppGameStateModel(isGameRunning: true))
}
