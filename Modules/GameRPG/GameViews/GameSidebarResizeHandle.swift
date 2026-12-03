// @copyright André Trettin

#if !os(tvOS)
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The grip a sidebar panel is resized with: drag it along `axis`, double tap it for the preset.
///
/// `value` is the size being changed, in points. The drag reports the size it came to, and
/// `direction` says which way along the axis makes it larger (-1 for a handle on the leading or
/// top edge of a panel, +1 for the divider that grows the panel above it).
struct GameSidebarResizeHandle: View {
    /// The axis the handle moves along: `.horizontal` changes a width, `.vertical` a height.
    let axis: Axis
    let value: CGFloat
    let direction: CGFloat
    let onChange: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var startValue: CGFloat?

    /// How far one step of the accessibility adjustment moves.
    private static let accessibilityStep: CGFloat = 40

    var body: some View {
        Capsule()
            .fill(.secondary.opacity(startValue == nil ? 0.5 : 0.9))
            .frame(
                width: axis == .horizontal ? Self.gripThickness : Self.gripLength,
                height: axis == .horizontal ? Self.gripLength : Self.gripThickness
            )
            .frame(
                width: axis == .horizontal ? Self.touchThickness : Self.touchLength,
                height: axis == .horizontal ? Self.touchLength : Self.touchThickness
            )
            .contentShape(.rect)
            .gesture(drag)
            .onTapGesture(count: 2, perform: onReset)
#if os(macOS)
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    (axis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
                case .ended:
                    NSCursor.arrow.set()
                }
            }
#endif
            .accessibilityElement()
            .accessibilityLabel(Text("Resize Panel", bundle: .module))
            .accessibilityAdjustableAction { adjustment in
                switch adjustment {
                case .increment: onChange(value + Self.accessibilityStep)
                case .decrement: onChange(value - Self.accessibilityStep)
                @unknown default: break
                }
            }
    }

    private var drag: some Gesture {
        // The global space: the handle moves with the panel it resizes, so its own space would feed back.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { gesture in
                let start = startValue ?? value
                startValue = start
                let translation = axis == .horizontal ? gesture.translation.width : gesture.translation.height
                onChange(start + direction * translation)
            }
            .onEnded { _ in
                startValue = nil
            }
    }

    private static let gripThickness: CGFloat = 5
    private static let gripLength: CGFloat = 40
    private static let touchThickness: CGFloat = 24
    private static let touchLength: CGFloat = 64
}

#Preview("Horizontal") {
    GameSidebarResizeHandle(axis: .horizontal, value: 300, direction: -1, onChange: { _ in }, onReset: {})
        .padding()
        .background(.thinMaterial)
}

#Preview("Vertical") {
    GameSidebarResizeHandle(axis: .vertical, value: 300, direction: -1, onChange: { _ in }, onReset: {})
        .padding()
        .background(.thinMaterial)
}
#endif
