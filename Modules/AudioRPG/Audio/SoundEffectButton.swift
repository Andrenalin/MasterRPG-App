// @copyright André Trettin

import CoreRPG
import SwiftUI

#Preview(traits: .mockData) {
    SoundEffectButton(itemId: AudioModel.previewId)
        .padding()
}

/// The game master's play button for a sound effect: the track plays at once on every device,
/// without a share first and without waiting for the players. See
/// `MasterController.sendSoundEffect(_:)`.
struct SoundEffectButton: View {
    let itemId: UUID

    /// Grows with Dynamic Type, like the share button beside other tracks.
    @ScaledMetric private var iconSize: CGFloat = 24

    @Environment(AudioRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions

    var body: some View {
        Button {
            Task {
                networkActions?.game(await root.gameController.share(id: itemId), .generic, nil)
            }
        } label: {
            Image(systemName: "speaker.wave.2")
                .foregroundStyle(Color.primary)
            #if !os(macOS)
                .frame(height: iconSize)
            #endif
        }
        .selectedRoundButton(title: String(localized: "Play Effect", bundle: .module), module: .audio, isSelected: false)
        .accessibilityLabel(Text("Play Effect", bundle: .module))
    }
}
