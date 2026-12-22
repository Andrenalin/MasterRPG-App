// @copyright André Trettin

import CoreRPG
import CharacterRPG
import SwiftUI
import TipKit

struct SelectedPlayerView: View {
    // Scaled with Dynamic Type instead of fixed points. See CODE_AUDIT_29 §8.7.
    @ScaledMetric private var spacing12: CGFloat = 12
    let root: GameRoot
    /// The card of the Solo Game: the Character is required (the story and the start buttons wait for it) and there are no join buttons.
    var isSolo = false

    @AppStorage(GameStorageKeys.lastPlayerUUID, store: .standard)
    private var playerUUID: String = ""

    @State private var selection: ItemSelectionModel = ItemSelectionModel()

    @Environment(AppWindowSizeModel.self) private var appSizeModel
    
    @Environment(\.navigator) private var navigator

    private var isCompactLayout: Bool {
        appSizeModel.mode == .compact
    }

    var body: some View {
        GroupBoxTV(isCard: true, withoutGroup: true) {
#if os(tvOS)
            VStack {
                TipView(MasterRPGTips.chooseCharacter)
                SelectedPlayerViewCharacterSelectionView(root: root, selection: selection)
            }
#else
            Group {
                if isCompactLayout {
                    VStack(alignment: .leading, spacing: spacing12) {
                        SelectedPlayerViewCharacterSelectionView(root: root, selection: selection)
                        
                        if root.gameModel.selectedCharacter != nil, !isSolo {
                            SelectedPlayerViewSharePlayStartView(root: root, isCompactLayout: isCompactLayout)
                        }
                    }
                } else {
                    // A ZStack (not an overlay) so the card grows to the
                    // options' height and their bottom padding is kept.
                    ZStack(alignment: .trailing) {
                        HStack(alignment: .top, spacing: spacing12) {
                            SelectedPlayerViewCharacterSelectionView(root: root, selection: selection)
                        }
                        if root.gameModel.selectedCharacter != nil, !isSolo {
                            SelectedPlayerViewSharePlayStartView(root: root, isCompactLayout: isCompactLayout)
                        }
                    }
                }
            }
            .popoverTip(MasterRPGTips.chooseCharacter)
#endif
        } label: {
            Label {
                Group {
                    if isSolo {
                        Text(root.gameModel.selectedCharacter != nil ? "Selected Character" : "Character missing", bundle: .module)
                    } else {
                        Text(root.gameModel.selectedCharacter != nil ? "Selected Player" : "Player missing", bundle: .module)
                    }
                }
                .font(.headline)
            } icon: {
                Image(systemName: "theatermasks.fill")
                    .imageScale(.large)
            }
#if os(macOS)
            .padding()
#endif
        }
        .themedSurface()
        .task {
            root.resetSelectedCharacter(uuidString: playerUUID)
            selection.resetSelection(itemId: root.gameModel.selectedCharacter, entryId: nil)
            updateTipSelection(root.gameModel.selectedCharacter)
        }
        // Not `initial`: at mount the selection is still empty, and the initial run wrote that
        // over the character `.task` restores. See CODE_AUDIT_30 §5.45.
        // The stored character changed (another window, an intent): it wins. Writing the old
        // picker selection back overwrote it. See CODE_AUDIT_31 §5.48.
        .onChange(of: playerUUID) {
            root.resetSelectedCharacter(uuidString: playerUUID)
        }
        .onChange(of: selection.itemId) {
            root.gameModel.selectedCharacter <=> selection.itemId
        }
        .onChange(of: root.gameModel.selectedCharacter, initial: false) { _, newCharacter in
            if let playerId = newCharacter {
                selection.resetSelection(itemId: playerId, entryId: nil)
                playerUUID <=> playerId.uuidString
            }
            updateTipSelection(newCharacter)
        }
    }

    private func updateTipSelection(_ characterId: UUID?) {
        MasterRPGTips.setSelectedCharacter(characterId != nil)
        guard characterId != nil else { return }
        Task {
            await MasterRPGTips.donateCharacterSelected()
        }
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.3)

private struct SelectedPlayerViewCharacterSelectionView: View {
    let root: GameRoot
    let selection: ItemSelectionModel

    @ViewBuilder
    var body: some View {
        root.characterRoot.viewController.dropChooseView(model: selection)
            .frame(maxWidth: .infinity)
#if os(macOS)
            .padding()
#endif
    }
}

private struct SelectedPlayerViewSharePlayStartView: View {
    // Scaled with Dynamic Type instead of fixed points. See CODE_AUDIT_29 §8.7.
    @ScaledMetric private var padding12: CGFloat = 12
    @ScaledMetric private var spacing12: CGFloat = 12
    let root: GameRoot
    let isCompactLayout: Bool

    var body: some View {
        // A phone-width layout lines the SharePlay and code buttons up in
        // one row, with a spacer opening up the space between them, instead
        // of stacking them so the card stays compact.
        let layout: AnyLayout = isCompactLayout
            ? AnyLayout(HStackLayout(spacing: spacing12))
            : AnyLayout(VStackLayout(alignment: .trailing, spacing: spacing12))

        return layout {
#if !os(tvOS)
            GameSharePlayButton(root: root)
            if isCompactLayout {
                Spacer()
            }
            SelectedPlayerViewPlayerJoinCodeButtonView(root: root)
#endif
        }
        .padding(padding12)
    }
}

#if !os(tvOS)

private struct SelectedPlayerViewPlayerJoinCodeButtonView: View {
    let root: GameRoot

    var body: some View {
        @Bindable var gameJoinCodeModel = root.gameJoinCodeModel
        return GameJoinCodeSetupButton(title: "Your Player Code", code: $gameJoinCodeModel.playerCode)
    }
}
#endif

#Preview(traits: .mockData) {
    SelectedPlayerView(root: .preview)
}
