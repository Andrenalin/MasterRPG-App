// @copyright André Trettin

import CoreRPG
import SwiftUI
import os.log

/// The game master's actions for one dice set in a running game: roll and share, add as focus,
/// share the result to one player or to all, and reset. The one list of `DiceInline` and of the
/// share button of a dice row, so both offer the same.
struct DiceGameMenuContent: View {
    let itemId: UUID
    /// The category the result is rolled and shared for; `nil` keeps the one the dice carries.
    let resultCategory: ResultCategory?
    /// Rolls the dice, after the menu has focused them. The caller decides what else follows a
    /// roll (an inline row shows the result).
    let onRoll: () -> Void
    var onReset: () -> Void = {}

    @Environment(DiceRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions
    @Environment(\.sharingControlActions) private var sharingControlActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            // Like the player's button: the dice is the focus the result shows in.
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.gameController.gameModel.focusItemIds <=> [itemId]
            }
            onRoll()
        } label: {
            Label { Text(rollShareTitle, bundle: .module) } icon: { Image(systemName: root.itemController.config.module.icon) }
        }

        Button {
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.gameController.gameModel.focusItemIds = [itemId]
            }
        } label: {
            Label { Text("Add as focus", bundle: .module) } icon: { Image(systemName: "house") }
        }

        ForEach(players) { player in
            Button {
                shareResult(to: player.id)
            } label: {
                Label { Text("Share to \(player.name)", bundle: .module) } icon: { Image(systemName: "square.and.arrow.up") }
            }
        }

        Button {
            shareResult(to: nil)
        } label: {
            Label { Text("Share to all", bundle: .module) } icon: { Image(systemName: "square.and.arrow.up") }
        }

        Button(role: .destructive) {
            withAnimation(Animation.default.reduced(if: reduceMotion)) {
                root.gameController.reset(for: itemId)
                onReset()
            }
        } label: {
            Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "trash.circle") }
        }
    }

    private var players: [SharingControlModel] {
        sharingControlActions.control?() ?? []
    }

    /// In a game the roll is shared. The two titles were the wrong way round. See CODE_AUDIT_31 §5.51.
    private var rollShareTitle: LocalizedStringKey {
        networkActions != nil ? "Roll & Share" : "Roll"
    }

    /// Sends the dice result to one player (or everyone for `nil`); a failure is logged, as the link
    /// path does, instead of leaving the menu entry without any effect. See CODE_AUDIT_26 §5.113.
    private func shareResult(to playerId: UUID?) {
        Task {
            do {
                let result = try await root.gameController.createGameData(for: itemId, resultCategory: resultCategory)
                networkActions?.game(result, .show, playerId)
            } catch {
                Logger.linkController.error("DiceGameMenuContent: Failed to share dice \(itemId, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            }
        }
    }
}
