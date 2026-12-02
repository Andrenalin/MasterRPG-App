// @copyright André Trettin

import CoreRPG
import SwiftUI
import os.log

struct DiceInline: View {
    let itemId: UUID
    let resultCategory: ResultCategory
    let player: Bool

    @Environment(DiceRootModel.self) private var root

    @Environment(AppGameStateModel.self) private var appGameStateModel
    @Environment(\.networkActions) private var networkActions
    @Environment(\.sharingControlActions) private var playerSharingActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    @Environment(\.entryRolls) private var entryRolls

    @State private var showResult = false

    /// Set when the dice belongs to a character value entry whose last roll is remembered.
    private var entryKey: EntryRollKey? {
        entryRolls == nil ? nil : EntryRollKey(resultCategory: resultCategory)
    }

    var body: some View {
        HStack {
            if !appGameStateModel.isGameRunning || player {
                Button {
                    withAnimation(Animation.default.reduced(if: reduceMotion)) {
                        root.gameController.gameModel.focusItemIds <=> [itemId]
                    }
                    rollAndShareDiceResult()
                } label: {
                    DiceInlineLabel(dice: root.gameController.gameItem(for: itemId))
                }
                .frame(minHeight: 44)
                #if os(visionOS)
                // The borderless style insets its highlight by ~8pt; plain keeps it on the label's shape.
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                #else
                .borderLessTVButtonStyle()
                #endif
            } else {
                MenuTV {
                    Button {
                        rollAndShareDiceResult()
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

                    if !player {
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
                    }

                    Button(role: .destructive) {
                        withAnimation(Animation.default.reduced(if: reduceMotion)) {
                            root.gameController.reset(for: itemId)
                            showResult = false
                        }
                    } label: {
                        Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "trash.circle") }
                    }
                } label: {
                    DiceInlineLabel(dice: root.gameController.gameItem(for: itemId))
                }
                .frame(minHeight: 44)
                #if !os(tvOS)
                .menuStyle(.button)
                #endif
                #if os(macOS)
                .fixedSize()
                #endif
            }
            if let entryKey {
                // A character value entry's dice keeps its last roll with the battle round, so the
                // sheet still shows it after the row was rebuilt.
                if let record = entryRolls?.record(for: entryKey) {
                    EntryRollLabel(record: record, icon: root.itemController.config.module.icon)
                        .animation(Animation.bouncy.reduced(if: reduceMotion), value: record)
                }
            } else if showResult {
                Label {
                    // Snaps to the new roll instead of cross-fading two texts of different length.
                    Text(verbatim: root.gameController.resultText(itemId: itemId))
                        .contentTransition(.identity)
                } icon: {
                    Image(systemName: root.itemController.config.module.icon)
                }
                    .animation(Animation.bouncy.reduced(if: reduceMotion), value: showResult)
            }
        }
#if os(visionOS)
        // Button and menu both draw their hover/pressed highlight with the border shape
        // (a capsule by default); match it to the label's rounded rect.
        .buttonBorderShape(.roundedRectangle(radius: DiceInlineLabel.cornerRadius))
#endif
    }
    
    private var players: [SharingControlModel] {
        playerSharingActions.control?() ?? []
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
                Logger.linkController.error("DiceInline: Failed to share dice \(itemId, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private func rollAndShareDiceResult() {
        withAnimation(Animation.default.reduced(if: reduceMotion)) {
            root.rollAndShare(diceId: itemId, networkActions: networkActions, resultCategory: resultCategory)
            showResult <=> true
        }
    }
}

/// Shared label style for `DiceInline`'s plain-button and menu-button
/// branches — was duplicated verbatim between the two; see CODE_AUDIT_13 §8.11.
private struct DiceInlineLabel: View {
    static let cornerRadius: CGFloat = 8

    let dice: DiceModel

    var body: some View {
        HStack {
            Label {
                Text(verbatim: dice.inlineText)
            } icon: {
                die.diceImage(for: die.die.max)
                    .resizable()
                    .frame(width: 32, height: 32)
            }
        }
        .padding(4)
        .foregroundStyle(.white)
        .background {
            Color.accentColor.clipShape(.rect(cornerRadius: Self.cornerRadius))
        }
#if os(visionOS)
        // The hover highlight must follow the drawn shape, not the style's default rounded rect.
        .contentShape(.hoverEffect, .rect(cornerRadius: Self.cornerRadius))
        .contentShape(.interaction, .rect(cornerRadius: Self.cornerRadius))
#endif
    }
    
    var die: DieModel {
        dice.dice.first ?? .empty
    }
}

#Preview {
    DiceInline(itemId: DiceModel.previewId, resultCategory: ResultCategory(id: UUID(), module: .dice), player: true)
        .padding()
        .environment(DiceRootModel.preview)
        .environment(AppGameStateModel(isGameRunning: true))
}
