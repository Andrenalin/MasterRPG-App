// @copyright André Trettin

#if os(iOS)
import CoreRPG
import SwiftUI

/// The sidebar view switches (primary view, other view, game master only battle round) as a
/// button column for the regular width (iPad). It hangs below the sidebar menu button and moves
/// with it when the sidebar opens.
struct IOSGameSidebarViewButtons: View {
    let isMaster: Bool
    let allowsPrimaryView: Bool
    /// A Solo Game: the Story View next to the Character View, and the Battle Round.
    var isSolo = false

    @Environment(GameScreenModel.self) private var gameScreenModel
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        VStack(spacing: GameScreenModel.mapOverlaySpacing) {
            ForEach(GameSidebarPrimaryView.views(isMaster: isMaster, isSolo: isSolo)) { view in
                IOSGameSidebarViewButton(
                    title: view.title,
                    systemImage: view.systemImage,
                    tintModule: view.tintModule,
                    isOn: primaryViewBinding(for: view)
                )
                .disabled(!allowsPrimaryView)
            }

            IOSGameSidebarViewButton(
                title: LocalizedStringResource("Other View", bundle: .module),
                systemImage: GameScreenModel.otherViewSystemImage,
                tintModule: .setting,
                isOn: otherViewBinding
            )

            if isMaster || isSolo {
                IOSGameSidebarViewButton(
                    title: LocalizedStringResource("Battle Round", bundle: .module),
                    systemImage: "shield.lefthalf.filled",
                    tintModule: .game,
                    isOn: battleRoundBinding
                )
            }
        }
    }

    private func primaryViewBinding(for view: GameSidebarPrimaryView) -> Binding<Bool> {
        Binding(
            get: { gameScreenModel.showMainTab == view.module },
            set: { isOn in
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.setSidebarPrimaryView(
                        isOn,
                        primaryModule: view.module,
                        allowsPrimaryView: allowsPrimaryView
                    )
                }
            }
        )
    }

    private var otherViewBinding: Binding<Bool> {
        Binding(
            get: { gameScreenModel.showSettingTab == .setting },
            set: { isOn in
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.setSidebarOtherView(isOn)
                }
            }
        )
    }

    private var battleRoundBinding: Binding<Bool> {
        Binding(
            get: { gameScreenModel.showsBattleRoundSidebar },
            set: { isOn in
                withAnimation(accessibilityReduceMotion ? nil : .default) {
                    gameScreenModel.setSidebarBattleRound(isOn)
                }
            }
        )
    }
}

/// One round glass toggle button, styled like the sidebar menu button above it.
private struct IOSGameSidebarViewButton: View {
    let title: LocalizedStringResource
    let systemImage: String
    let tintModule: NetworkModules
    @Binding var isOn: Bool

    @Environment(\.appTheme) private var theme

    var body: some View {
        let glass: Glass = if isOn {
            .regular.tint(theme.tint(for: tintModule).opacity(0.7)).interactive()
        } else {
            .regular.interactive()
        }

        Button {
            isOn.toggle()
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .symbolVariant(isOn ? .fill : .none)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.plain)
        .imageScale(.large)
        .padding(8)
        .contentShape(.circle)
        .glassEffect(glass, in: .circle)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(Text(title))
    }
}

#Preview {
    IOSGameSidebarViewButtons(isMaster: true, allowsPrimaryView: true)
        .environment(GameScreenModel())
}

#Preview("Solo") {
    IOSGameSidebarViewButtons(isMaster: false, allowsPrimaryView: true, isSolo: true)
        .environment(GameScreenModel())
}
#endif
