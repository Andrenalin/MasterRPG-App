// @copyright André Trettin

import CoreGraphics

/// The width rules of the inspector panel in a module's detail view. Pure, so they can be tested.
enum InspectorPanelSizing {
    /// The narrowest the panel can be dragged to.
    static let minimumWidth: CGFloat = 240

    /// The width before the person has dragged the panel.
    static let presetWidth: CGFloat = 300

    /// The most of the detail view's width the panel may take, so the detail stays reachable.
    static let maximumShare: CGFloat = 0.8

    /// The width to lay the panel out with: the stored one or the preset, kept inside the limits.
    /// The upper limit does not apply while the detail view is not measured (`containerWidth` is 0).
    static func width(stored: CGFloat?, containerWidth: CGFloat) -> CGFloat {
        clamped(stored ?? presetWidth, containerWidth: containerWidth)
    }

    static func clamped(_ width: CGFloat, containerWidth: CGFloat) -> CGFloat {
        guard width.isFinite else { return presetWidth }
        let maximum = containerWidth > 0
            ? max(minimumWidth, containerWidth * maximumShare)
            : CGFloat.greatestFiniteMagnitude
        return min(max(width, minimumWidth), maximum)
    }
}
