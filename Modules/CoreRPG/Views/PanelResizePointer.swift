// @copyright André Trettin

#if os(iOS)
import SwiftUI
import UIKit

/// The pointer of an iPad with a mouse or trackpad over a resize handle: the pointer morphs into a
/// slim beam with an arrow on each side, like over the divider of the system's split view.
///
/// SwiftUI has no pointer style for iOS (`pointerStyle(_:)` is macOS and visionOS only), so this
/// lays a view with a `UIPointerInteraction` behind the handle and gives it the handle's frame.
/// The view takes no touches itself: gesture recognizers of the ancestors, which carry the
/// handle's SwiftUI gestures, receive the touches that hit it all the same.
struct PanelResizePointer: UIViewRepresentable {
    /// The axis the handle moves along: `.horizontal` changes a width, `.vertical` a height.
    let axis: Axis

    func makeUIView(context: Context) -> PanelResizePointerView {
        PanelResizePointerView(axis: axis)
    }

    func updateUIView(_ uiView: PanelResizePointerView, context: Context) {
        uiView.axis = axis
    }
}

/// Fills the frame of the handle and shows the resize pointer over it.
final class PanelResizePointerView: UIView, UIPointerInteractionDelegate {
    var axis: Axis

    init(axis: Axis) {
        self.axis = axis
        super.init(frame: .zero)
        backgroundColor = .clear
        addInteraction(UIPointerInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        // The beams of UIKit are centered on the pointer. A column resizes along x: a vertical beam with an arrow on each side.
        switch axis {
        case .horizontal:
            let style = UIPointerStyle(shape: .verticalBeam(length: Self.beamLength), constrainedAxes: [])
            style.accessories = [.arrow(.left), .arrow(.right)]
            return style
        case .vertical:
            let style = UIPointerStyle(shape: .horizontalBeam(length: Self.beamLength), constrainedAxes: [])
            style.accessories = [.arrow(.top), .arrow(.bottom)]
            return style
        }
    }

    private static let beamLength: CGFloat = 20
}
#endif
