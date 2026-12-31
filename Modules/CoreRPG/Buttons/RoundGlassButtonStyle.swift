// @copyright André Trettin

import SwiftUI

public extension View {
    func selectedRoundButton(title: String, module: NetworkModules, isSelected: Bool) -> some View {
        modifier(SelectedRoundButtonViewModifier(title: title, module: module, isSelected: isSelected))
    }

    /// The square box of a round button's symbol. The button's circle follows the narrower side of
    /// its label, so without it a narrow symbol (flashlight, pointing hand) gets a smaller button
    /// than the others in its row.
    func roundButtonIconFrame() -> some View {
        modifier(RoundButtonIconFrameViewModifier())
    }
}

private struct RoundButtonIconFrameViewModifier: ViewModifier {
    /// Grows with Dynamic Type instead of a fixed 24 pt. See CODE_AUDIT_18 §8.3.
    @ScaledMetric private var side: CGFloat = 24

    func body(content: Content) -> some View {
        content.frame(width: side, height: side)
    }
}

struct SelectedRoundButtonViewModifier: ViewModifier {
    let title: String
    let module: NetworkModules
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .labelStyle(.iconOnly)
            .imageScale(.large)
            .padding(8)
            .contentShape(.circle)
            .modifier(
                GameWindowButtonAppearance(
                    module: module,
                    isWindowPresented: isSelected
                )
            )
            .help(title)
            .accessibilityLabel(title)
    }
}
