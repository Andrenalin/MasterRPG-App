// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import Foundation
import Testing

@testable import GameRPG

@Suite("Pin standee layout", .tags(.table3D))
struct PinStandeeLayoutTests {
    private let diameter: Float = 0.04

    @Test("A tall figure is limited by the height")
    func tallFigureFitsHeight() {
        let layout = PinStandeeLayout(aspect: 0.5, diameter: diameter)

        #expect(abs(layout.height - diameter * PinStandeeLayout.maximumHeightFactor) < 1e-6)
        #expect(abs(layout.width - layout.height * 0.5) < 1e-6)
        #expect(layout.width <= diameter * PinStandeeLayout.maximumWidthFactor)
    }

    @Test("A wide creature is limited by the width and keeps its aspect")
    func wideCreatureFitsWidth() {
        let layout = PinStandeeLayout(aspect: 3, diameter: diameter)

        #expect(abs(layout.width - diameter * PinStandeeLayout.maximumWidthFactor) < 1e-6)
        #expect(abs(layout.width / layout.height - 3) < 1e-4)
        #expect(layout.height <= diameter * PinStandeeLayout.maximumHeightFactor)
    }

    @Test("An invalid aspect falls back to a square instead of a degenerate mesh", arguments: [Float.nan, 0, -2, .infinity])
    func invalidAspectFallsBack(aspect: Float) {
        let layout = PinStandeeLayout(aspect: aspect, diameter: diameter)

        #expect(layout.width > 0)
        #expect(layout.height > 0)
        #expect(layout.width.isFinite && layout.height.isFinite)
    }

    @Test("A known height scales the figure and keeps the aspect")
    func heightScaleKeepsAspect() {
        let base = PinStandeeLayout(aspect: 0.5, diameter: diameter)
        let dwarf = PinStandeeLayout(aspect: 0.5, diameter: diameter, heightScale: 0.74)

        #expect(abs(dwarf.height - base.height * 0.74) < 1e-6)
        #expect(abs(dwarf.width - base.width * 0.74) < 1e-6)
        #expect(abs(dwarf.width / dwarf.height - 0.5) < 1e-4)
    }

    @Test("A known height decides the height alone: a wide cutout is not made shorter")
    func knownHeightIgnoresCutoutWidth() {
        // A dwarf holding a hammer is a wide cutout; without a height it would shrink to the
        // width limit and look shorter than a dwarf without one.
        let guessed = PinStandeeLayout(aspect: 1.2, diameter: diameter)
        let known = PinStandeeLayout(aspect: 1.2, diameter: diameter, heightScale: 0.75)
        let slim = PinStandeeLayout(aspect: 0.6, diameter: diameter, heightScale: 0.75)

        #expect(guessed.height < diameter * PinStandeeLayout.maximumHeightFactor)
        #expect(abs(known.height - slim.height) < 1e-6)
        #expect(abs(known.height - diameter * PinStandeeLayout.maximumHeightFactor * 0.75) < 1e-6)
        #expect(abs(known.width / known.height - 1.2) < 1e-4)
    }

    @Test("A known height still shrinks a figure that is extremely wide")
    func knownHeightLimitsExtremeWidth() {
        let layout = PinStandeeLayout(aspect: 8, diameter: diameter, heightScale: 1)

        #expect(abs(layout.width - diameter * PinStandeeLayout.maximumKnownHeightWidthFactor) < 1e-6)
        #expect(abs(layout.width / layout.height - 8) < 1e-3)
    }

    @Test("No scale, or an invalid one, leaves the layout as it was", arguments: [Float.nan, 0, -1, .infinity])
    func invalidHeightScaleIsStandard(scale: Float) {
        for aspect: Float in [0.5, 3] {
            let base = PinStandeeLayout(aspect: aspect, diameter: diameter)

            #expect(PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: scale) == base)
            #expect(PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: nil) == base)
        }
    }

    @Test("The hit box follows the scaled figure")
    func collisionBoxFollowsHeightScale() {
        let layout = PinStandeeLayout(aspect: 0.6, diameter: diameter, heightScale: 1.5)
        let size = layout.collisionSize(diameter: diameter)

        #expect(abs(size.y - (PinStandeeLayout.bottomY + layout.height)) < 1e-6)
    }

    @Test("The hit box starts at the table surface and covers the figure and the base")
    func collisionBoxCoversFigure() {
        let layout = PinStandeeLayout(aspect: 0.6, diameter: diameter)
        let size = layout.collisionSize(diameter: diameter)
        let bottom = layout.collisionCenterY() - size.y / 2
        let top = layout.collisionCenterY() + size.y / 2

        #expect(abs(bottom) < 1e-6)
        #expect(top >= PinStandeeLayout.bottomY + layout.height - 1e-6)
        #expect(size.x >= diameter)
        // Square footprint: the figure is billboarded and can face any direction.
        #expect(size.z == size.x)
    }

    @Test("A fallen figure is centred on the base and sits between the disc and the death marks")
    func fallenFigureIsCentred() {
        let layout = PinStandeeLayout(aspect: 0.5, diameter: diameter)

        #expect(abs(layout.fallenRootZ - layout.height / 2) < 1e-6)
        #expect(PinStandeeLayout.fallenY > PinStandeeLayout.bottomY)
        // The death-mark bars are at local Y 0.006 with a 1 mm height.
        #expect(PinStandeeLayout.fallenY < 0.0055)
    }
}
#endif
