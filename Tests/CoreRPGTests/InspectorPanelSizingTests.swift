// @copyright André Trettin

import CoreGraphics
import Testing
@testable import CoreRPG

@Suite("Inspector panel sizing")
struct InspectorPanelSizingTests {
    @Test("Without a dragged width the panel has the preset")
    func preset() {
        #expect(InspectorPanelSizing.width(stored: nil, containerWidth: 1000) == InspectorPanelSizing.presetWidth)
    }

    @Test("A dragged width is kept inside the limits")
    func clampsDraggedWidth() {
        #expect(InspectorPanelSizing.width(stored: 10, containerWidth: 1000) == InspectorPanelSizing.minimumWidth)
        #expect(InspectorPanelSizing.width(stored: 900, containerWidth: 1000) == 800)
        #expect(InspectorPanelSizing.width(stored: 400, containerWidth: 1000) == 400)
    }

    @Test("A narrow detail view never pushes the maximum below the minimum")
    func narrowContainer() {
        #expect(InspectorPanelSizing.width(stored: 500, containerWidth: 200) == InspectorPanelSizing.minimumWidth)
    }

    @Test("An unmeasured detail view has no upper limit")
    func unmeasuredContainer() {
        #expect(InspectorPanelSizing.width(stored: 900, containerWidth: 0) == 900)
    }

    @Test("A width that is not finite falls back to the preset")
    func notFinite() {
        #expect(InspectorPanelSizing.clamped(.nan, containerWidth: 1000) == InspectorPanelSizing.presetWidth)
        #expect(InspectorPanelSizing.clamped(.infinity, containerWidth: 1000) == InspectorPanelSizing.presetWidth)
    }
}
