// @copyright André Trettin

#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import CoreRPG

/// A pointer over a resize handle only changes its shape when UIKit finds a pointer interaction on the view it hits or on one of
/// that view's ancestors. These tests hit-test a hosted handle the way UIKit does for a pointer and ask what it would find.
@MainActor
@Suite("Panel resize pointer")
struct PanelResizePointerTests {
    private func hostedView(axis: Axis) throws -> (view: UIWindow, handleCenter: CGPoint) {
        let size = CGSize(width: 600, height: 400)
        let handle = PanelResizeHandle(axis: axis, value: 300, direction: -1, onChange: { _ in }, onReset: {})
        let content = ZStack(alignment: axis == .horizontal ? .leading : .top) {
            Color.gray
            handle
        }
        .frame(width: size.width, height: size.height)
        .ignoresSafeArea()
        // A logic test has no window scene, and every UIWindow initializer without one is deprecated on OS 26.
        // The hit test only needs a window the hosting view is in, so it is created through NSObject's initializer.
        let windowType: NSObject.Type = UIWindow.self
        let window = try #require(windowType.init() as? UIWindow)
        window.frame = CGRect(origin: .zero, size: size)
        let controller = UIHostingController(rootView: content)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        let center = axis == .horizontal
            ? CGPoint(x: PanelResizeHandle.touchThickness / 2, y: size.height / 2)
            : CGPoint(x: size.width / 2, y: PanelResizeHandle.touchThickness / 2)
        return (window, center)
    }

    /// The pointer styles UIKit would ask for, nearest view first.
    private func pointerStyles(at point: CGPoint, in root: UIView) -> [UIPointerStyle] {
        var styles: [UIPointerStyle] = []
        var view = root.hitTest(point, with: nil)
        while let current = view {
            for case let interaction as UIPointerInteraction in current.interactions {
                let region = UIPointerRegion(rect: current.bounds)
                if let style = interaction.delegate?.pointerInteraction?(interaction, styleFor: region) {
                    styles.append(style)
                }
            }
            view = current.superview
        }
        return styles
    }

    @Test("A column handle shows a beam with arrows to the left and right", arguments: [Axis.horizontal, .vertical])
    func handleShowsResizePointer(axis: Axis) throws {
        let (view, center) = try hostedView(axis: axis)
        let style = try #require(pointerStyles(at: center, in: view).first)
        #expect(style.accessories.count == 2)
    }

    @Test("Away from the handle the pointer is left alone")
    func noPointerAwayFromHandle() throws {
        let (view, _) = try hostedView(axis: .horizontal)
        #expect(pointerStyles(at: CGPoint(x: 400, y: 200), in: view).isEmpty)
    }
}
#endif
