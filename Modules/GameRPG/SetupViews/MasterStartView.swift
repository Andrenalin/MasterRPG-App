// @copyright André Trettin

import CoreRPG
import SwiftUI
import TipKit

struct MasterStartView: View {
    let root: GameRoot
    
    @Environment(AppGameStateModel.self) private var appGameStateModel
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(\.navigator) private var navigator
    @Environment(\.supporterTier) private var supporterTier
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    
    var sharePlayStore: RPGSharePlayController {
        root.networkStore.sharePlayStore
    }
    
    @State private var startSharePlayAnimation: Bool = false
    /// Set in the button action itself, not in its task: a second tap is refused before the
    /// first start has run at all, and one that lands after the game started would otherwise
    /// reach `startMaster` again and stop it. See CODE_AUDIT_21 §3.2.
    @State private var isStarting = false
    
    var body: some View {
        if root.gameModel.selectedAdventure != nil {
            Button {
                guard !isStarting else { return }
                isStarting = true
                Task {
                    await startGame()
                    isStarting = false
                }
            } label: {
                Label {
                    Text(title(), bundle: .module)
                } icon: {
                    Image(systemName: "play.square.stack")
                        .imageScale(.large)
                }
                .padding()
            }
            .borderLessTVButtonStyle()
            .disabled(isStarting)
            .overlay {
                MasterStartViewOverlayAnimationView(startSharePlayAnimation: startSharePlayAnimation, accessibilityReduceMotion: accessibilityReduceMotion)
            }
            .animation(
                // Repeats only while SharePlay can start: the repeating animation also drove the
                // change back to false, so the ring kept pulsing after SharePlay ended.
                // See CODE_AUDIT_31 §8.3.
                startSharePlayAnimation && !accessibilityReduceMotion
                    ? .easeOut(duration: 0.6).delay(1).repeatForever(autoreverses: false)
                    : nil,
                value: startSharePlayAnimation
            )
            .onChange(of: sharePlayStore.canActivateSharePlay, initial: true) {
                startSharePlayAnimation = sharePlayStore.canActivateSharePlay
            }
            .popoverTip(
                navigator.isPresenting ? nil : MasterRPGTips.startOrJoinGame
            )
        }
    }

    @MainActor
    func title() -> LocalizedStringKey {
        if sharePlayStore.canActivateSharePlay {
            return "Host Game"
        } else {
            return "Start Game"
        }
    }
    
    @MainActor
    func startGame() async {
        await root.startMaster(supporterTier: supporterTier)
        guard root.gameModel.gameConfig.state == .started else {
            appGameStateModel.gameModus = .edit
            return
        }
        appGameStateModel.gameModus = .master
        await MasterRPGTips.donateGameStartedOrJoined()
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.3)

private struct MasterStartViewOverlayAnimationView: View {
    let startSharePlayAnimation: Bool
    let accessibilityReduceMotion: Bool

    var body: some View {
        Capsule()
            .stroke(Color.accentColor, lineWidth: 4)
            .scaleEffect(startSharePlayAnimation && !accessibilityReduceMotion ? 2 : 1)
            .opacity(startSharePlayAnimation && !accessibilityReduceMotion ? 0 : 1)
            .accessibilityHidden(true)
    }
}

#Preview {
    MasterStartView(root: .preview)
        .padding(30)
        .environment(AppSettingsModel())
}
