// @copyright André Trettin

#if os(iOS)
import SwiftUI
import UIKit

/// The touch surface of a resize handle on iOS: it carries the drag and the double tap of the handle and the pointer of an iPad
/// with a mouse or trackpad, which morphs into a slim beam with an arrow on each side, like over the divider of the system's
/// split view.
///
/// SwiftUI has no pointer style for iOS (`pointerStyle(_:)` is macOS and visionOS only), and a view behind the handle is never
/// the one UIKit finds under the pointer (SwiftUI's own hit test answers with the hosting view). So the surface lies over the
/// handle and, being the view that is hit, owns the pointer interaction and the gesture recognizers too: a SwiftUI gesture
/// below it would get no touches.
struct PanelResizeSurface: UIViewRepresentable {
    /// The axis the handle moves along: `.horizontal` changes a width, `.vertical` a height.
    let axis: Axis
    /// A drag starts.
    let onBegin: () -> Void
    /// The drag moved by this much along the axis since it started, in points on the screen.
    let onChange: (CGFloat) -> Void
    let onEnd: () -> Void
    /// A double tap.
    let onReset: () -> Void

    func makeUIView(context: Context) -> PanelResizeSurfaceView {
        PanelResizeSurfaceView()
    }

    func updateUIView(_ uiView: PanelResizeSurfaceView, context: Context) {
        uiView.axis = axis
        uiView.onBegin = onBegin
        uiView.onChange = onChange
        uiView.onEnd = onEnd
        uiView.onReset = onReset
    }
}

final class PanelResizeSurfaceView: UIView, UIPointerInteractionDelegate {
    var axis = Axis.horizontal
    var onBegin: () -> Void = {}
    var onChange: (CGFloat) -> Void = { _ in }
    var onEnd: () -> Void = {}
    var onReset: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // The surface is not an accessibility element: the handle's SwiftUI view carries the label and the adjustable action.
        isAccessibilityElement = false
        addInteraction(UIPointerInteraction(delegate: self))

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            onBegin()
            reportTranslation(of: recognizer)
        case .changed:
            reportTranslation(of: recognizer)
        case .ended, .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }

    /// In the space of the window: the handle moves with the panel it resizes, so its own space would feed back.
    private func reportTranslation(of recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: nil)
        onChange(axis == .horizontal ? translation.x : translation.y)
    }

    @objc private func handleDoubleTap() {
        onReset()
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        // The beams of UIKit are centered on the pointer. A width changes along x: a vertical beam with an arrow on each side.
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
