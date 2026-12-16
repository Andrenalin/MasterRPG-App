// @copyright André Trettin

#if os(iOS)
import SwiftUI
import UIKit

/// The pointer of an iPad with a mouse or trackpad over a resize handle: the pointer morphs into a
/// slim beam with an arrow on each side, like over the divider of the system's split view.
///
/// SwiftUI has no pointer style for iOS (`pointerStyle(_:)` is macOS and visionOS only), so this
/// lays a `UIPointerInteraction` behind the handle. The interaction sits on the window and answers
/// with the handle's frame as its region; that way the handle's SwiftUI gestures stay untouched
/// and the pointer needs no view of its own that would catch the touches.
struct PanelResizePointer: UIViewRepresentable {
    /// The axis the handle moves along: `.horizontal` changes a width, `.vertical` a height.
    let axis: Axis

    func makeCoordinator() -> PanelResizePointerCoordinator {
        PanelResizePointerCoordinator(axis: axis)
    }

    func makeUIView(context: Context) -> PanelResizePointerAnchorView {
        let view = PanelResizePointerAnchorView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        context.coordinator.anchorView = view
        return view
    }

    func updateUIView(_ uiView: PanelResizePointerAnchorView, context: Context) {
        context.coordinator.axis = axis
    }
}

/// Marks the frame of the handle and hands its window to the coordinator.
final class PanelResizePointerAnchorView: UIView {
    weak var coordinator: PanelResizePointerCoordinator?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        coordinator?.attach(to: window)
    }
}

@MainActor
final class PanelResizePointerCoordinator: NSObject, UIPointerInteractionDelegate {
    var axis: Axis
    weak var anchorView: PanelResizePointerAnchorView?
    private weak var interactionView: UIView?
    private var interaction: UIPointerInteraction?

    init(axis: Axis) {
        self.axis = axis
    }

    isolated deinit {
        detach()
    }

    func attach(to window: UIWindow?) {
        guard interactionView !== window else { return }
        detach()
        guard let window else { return }
        let interaction = UIPointerInteraction(delegate: self)
        window.addInteraction(interaction)
        self.interaction = interaction
        interactionView = window
    }

    private func detach() {
        if let interaction, let interactionView {
            interactionView.removeInteraction(interaction)
        }
        interaction = nil
        interactionView = nil
    }

    func pointerInteraction(
        _ interaction: UIPointerInteraction,
        regionFor request: UIPointerRegionRequest,
        defaultRegion: UIPointerRegion
    ) -> UIPointerRegion? {
        guard let anchorView, let interactionView else { return nil }
        // Read the frame now: the handle moves with the panel it resizes.
        let frame = anchorView.convert(anchorView.bounds, to: interactionView)
        guard frame.contains(request.location) else { return nil }
        return UIPointerRegion(rect: frame, identifier: axis == .horizontal ? "column" : "row")
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        let isColumn = axis == .horizontal
        let beam = CGRect(
            x: 0,
            y: 0,
            width: isColumn ? Self.beamThickness : Self.beamLength,
            height: isColumn ? Self.beamLength : Self.beamThickness
        )
        let style = UIPointerStyle(
            shape: .roundedRect(beam, radius: Self.beamThickness / 2),
            constrainedAxes: []
        )
        style.accessories = isColumn
            ? [.arrow(.left), .arrow(.right)]
            : [.arrow(.top), .arrow(.bottom)]
        return style
    }

    private static let beamThickness: CGFloat = 3
    private static let beamLength: CGFloat = 20
}
#endif
