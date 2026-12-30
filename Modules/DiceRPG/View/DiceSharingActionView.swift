// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The share of a dice row in the dice list and the link window. Standard sharing sends the dice
/// reference, which does nothing for dice, so this offers what `DiceInline` offers instead: the
/// game master gets the roll, focus, share to a player or to all and reset menu; a player focuses
/// the dice and rolls them.
struct DiceSharingActionView: View, Equatable {
    let itemId: UUID

    @Environment(AppGameStateModel.self) private var appGameStateModel

    var body: some View {
        if appGameStateModel.isGameRunning {
            if appGameStateModel.gameModus == .player {
                DicePlayerRollButton(itemId: itemId)
            } else {
                DiceMasterShareMenu(itemId: itemId)
            }
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.itemId == rhs.itemId
    }
}

private struct DiceMasterShareMenu: View {
    let itemId: UUID

    @Environment(DiceRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MenuTV {
            DiceGameMenuContent(itemId: itemId, resultCategory: nil) {
                withAnimation(Animation.default.reduced(if: reduceMotion)) {
                    root.rollAndShare(diceId: itemId, networkActions: networkActions, resultCategory: nil)
                }
            }
        } label: {
            Label { Text("Share", bundle: .module) } icon: { Image(systemName: "square.and.arrow.up") }
        }
#if !os(tvOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .selectedRoundButton(title: String(localized: "Share", bundle: .module), module: .dice, isSelected: false)
#endif
    }

}

/// Like the player's button of `DiceInline`: focuses the dice, then rolls and shares them.
private struct DicePlayerRollButton: View {
    let itemId: UUID

    @Environment(DiceRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.gameController.gameModel.focusItemIds <=> [itemId]
            }
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.rollAndShare(diceId: itemId, networkActions: networkActions, resultCategory: nil)
            }
        } label: {
            Label { Text("Roll", bundle: .module) } icon: { Image(systemName: root.itemController.config.module.icon) }
        }
        .selectedRoundButton(title: String(localized: "Roll", bundle: .module), module: .dice, isSelected: false)
    }
}

#Preview(traits: .mockData) {
    DiceSharingActionView(itemId: MockData.previewId)
        .padding()
        .environment(AppGameStateModel(isGameRunning: true))
}
