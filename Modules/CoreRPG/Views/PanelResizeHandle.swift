// @copyright André Trettin

#if !os(tvOS)
import SwiftUI

/// The grip a sidebar panel is resized with: drag it along `axis`, double tap it for the preset.
///
/// `value` is the size being changed, in points. The drag reports the size it came to, and
/// `direction` says which way along the axis makes it larger (-1 for a handle on the leading or
/// top edge of a panel, +1 for the divider that grows the panel above it).
///
/// Shared by the game's sidebar panels and the detail view's inspector panel.
public struct PanelResizeHandle: View {
    /// The axis the handle moves along: `.horizontal` changes a width, `.vertical` a height.
    let axis: Axis
    let value: CGFloat
    let direction: CGFloat
    let onChange: (CGFloat) -> Void
    let onReset: () -> Void

    public init(
        axis: Axis,
        value: CGFloat,
        direction: CGFloat,
        onChange: @escaping (CGFloat) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.axis = axis
        self.value = value
        self.direction = direction
        self.onChange = onChange
        self.onReset = onReset
    }

    @State private var startValue: CGFloat?
#if !os(iOS)
    /// Falls back by itself also when the drag is cancelled, which `onEnded` does not hear of.
    @GestureState private var isDragging = false
#endif

    /// How far one step of the accessibility adjustment moves.
    private static let accessibilityStep: CGFloat = 40

    public var body: some View {
        // The grabber of a sheet in Apple Maps: a short, slim capsule lying just inside the panel's
        // edge, in a quiet tint that firms up while it is dragged.
        Capsule()
            // A fixed color, not a hierarchical style: those follow the foreground style of
            // wherever the handle sits, so the grabbers of different panels would not match.
            .fill(Color.primary.opacity(startValue == nil ? 0.25 : 0.45))
            .frame(
                width: axis == .horizontal ? Self.gripThickness : Self.gripLength,
                height: axis == .horizontal ? Self.gripLength : Self.gripThickness
            )
            .padding(axis == .horizontal ? .leading : .top, Self.gripInset)
            .frame(
                width: axis == .horizontal ? Self.touchThickness : Self.touchLength,
                height: axis == .horizontal ? Self.touchLength : Self.touchThickness,
                alignment: axis == .horizontal ? .leading : .top
            )
            .contentShape(.rect)
#if os(iOS)
            // SwiftUI has no pointer style on iOS: the arrows of the system split view divider come from UIKit, and that
            // surface carries the drag and the double tap as well, since it is the view that is hit.
            .overlay(
                PanelResizeSurface(
                    axis: axis,
                    onBegin: { startValue = value },
                    onChange: { translation in onChange((startValue ?? value) + direction * translation) },
                    onEnd: { startValue = nil },
                    onReset: onReset
                )
            )
#else
            .gesture(drag)
            .onTapGesture(count: 2, perform: onReset)
            .onChange(of: isDragging) {
                if !isDragging { startValue = nil }
            }
#endif
#if os(visionOS)
            .hoverEffect(.highlight)
#endif
#if os(macOS)
            .pointerStyle(axis == .horizontal ? .columnResize : .rowResize)
#endif
            .accessibilityElement()
            .accessibilityLabel(Text("Resize Panel", bundle: .module))
            .accessibilityValue(Text(Double(value), format: .number.precision(.fractionLength(0))))
            .accessibilityAction(named: Text("Reset Size", bundle: .module), onReset)
            .accessibilityAdjustableAction { adjustment in
                switch adjustment {
                case .increment: onChange(value + Self.accessibilityStep)
                case .decrement: onChange(value - Self.accessibilityStep)
                @unknown default: break
                }
            }
    }

#if !os(iOS)
    private var drag: some Gesture {
        // The global space: the handle moves with the panel it resizes, so its own space would feed back.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in
                isDragging = true
            }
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
#endif

    private static let gripThickness: CGFloat = 5
    private static let gripLength: CGFloat = 36
    /// The gap between the panel's edge and the grabber.
    private static let gripInset: CGFloat = 6
    /// The strip along a panel's edge a content-free grabber needs: the inset, the grabber and a gap.
    public static let edgeReservation: CGFloat = 16
    /// The handle's extent across its axis, from the panel's edge. A divider lying on a panel's
    /// edge is placed half of this beyond it, so the handle sits inside that panel.
    public static let touchThickness: CGFloat = 24
    private static let touchLength: CGFloat = 64
}

#Preview("Horizontal") {
    PanelResizeHandle(axis: .horizontal, value: 300, direction: -1, onChange: { _ in }, onReset: {})
        .padding()
        .background(.thinMaterial)
}

#Preview("Vertical") {
    PanelResizeHandle(axis: .vertical, value: 300, direction: -1, onChange: { _ in }, onReset: {})
        .padding()
        .background(.thinMaterial)
}
#endif
