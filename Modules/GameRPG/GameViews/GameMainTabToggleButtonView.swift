// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Simple toggle button for iOS, iPadOS, and tvOS (show/hide only).
struct GameMainTabToggleButtonView: View {
    /// Grows with Dynamic Type instead of a fixed 24 pt. See CODE_AUDIT_18 §8.3.
    @ScaledMetric private var iconSize: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let isMaster: Bool
    @Binding var isShown: Bool

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        Button {
            withAnimation(accessibilityReduceMotion ? nil : .default) {
                isShown.toggle()
            }
        } label: {
            Image(systemName: NetworkModules.game.icon)
#if os(iOS)
                .frame(height: iconSize)
#elseif os(tvOS)
                // tvOS has no selected button style; the filled symbol shows the state.
                .symbolVariant(isShown ? .fill : .none)
#endif
        }
        .selectedBorderedStype(isSelected: isShown)
        .accessibilityLabel(Text(Self.accessibilityTitle(isMaster: isMaster, isShown: isShown)))
    }

    /// Names the side view the button shows: the Adventure for the master, the Character for a
    /// player. "Show game view inline" named neither, and `isMaster` went unused.
    /// See CODE_AUDIT_30 §8.5.
    static func accessibilityTitle(isMaster: Bool, isShown: Bool) -> String {
        switch (isMaster, isShown) {
        case (true, true): String(localized: "Hide Adventure", bundle: .module)
        case (true, false): String(localized: "Show Adventure", bundle: .module)
        case (false, true): String(localized: "Hide Character", bundle: .module)
        case (false, false): String(localized: "Show Character", bundle: .module)
        }
    }
}

#Preview("Toggle (iOS/tvOS)") {
    GameMainTabToggleButtonView(isMaster: true, isShown: .constant(true))
        .padding()
        .background(.ultraThinMaterial)
}
