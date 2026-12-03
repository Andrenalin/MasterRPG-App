// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Testing

@testable import GameRPG

@Suite("Game sidebar sizes")
struct GameSidebarSizesTests {
    @Test("A missing size is the preset")
    func missingSizeIsNil() {
        let sizes = GameSidebarSizes()

        #expect(sizes.isEmpty)
        #expect(sizes.width(of: .game, in: .single) == nil)
        #expect(sizes.fraction(in: .bottom) == nil)
        #expect(sizes.json.isEmpty)
    }

    @Test("Widths are kept per panel and layout")
    func widthsAreScoped() {
        var sizes = GameSidebarSizes()
        sizes.setWidth(420, of: .game, in: .vertical)
        sizes.setWidth(310, of: .battle, in: .vertical)

        #expect(sizes.width(of: .game, in: .vertical) == 420)
        #expect(sizes.width(of: .battle, in: .vertical) == 310)
        #expect(sizes.width(of: .modules, in: .vertical) == nil)
        #expect(sizes.width(of: .game, in: .single) == nil)
    }

    @Test("The sizes survive the settings string")
    func jsonRoundTrip() {
        var sizes = GameSidebarSizes()
        sizes.setWidth(420, of: .game, in: .single)
        sizes.setFraction(0.65, in: .horizontal)

        let restored = GameSidebarSizes(json: sizes.json)

        #expect(restored == sizes)
        #expect(restored.json == sizes.json)
    }

    @Test("Unreadable or invalid stored values are dropped")
    func invalidJsonIsIgnored() {
        #expect(GameSidebarSizes(json: "not json").isEmpty)
        #expect(GameSidebarSizes(json: #"{"single.game": -3, "single.modules": 280}"#).width(of: .game, in: .single) == nil)
        #expect(GameSidebarSizes(json: #"{"single.game": -3, "single.modules": 280}"#).width(of: .modules, in: .single) == 280)
    }

    @Test("Resetting a layout leaves the others alone")
    func resetIsScoped() {
        var sizes = GameSidebarSizes()
        sizes.setWidth(420, of: .game, in: .single)
        sizes.setFraction(0.6, in: .horizontal)
        sizes.setWidth(380, of: .game, in: .vertical)

        sizes.reset(.single)
        sizes.reset(.horizontal)

        #expect(sizes.width(of: .game, in: .single) == nil)
        #expect(sizes.fraction(in: .horizontal) == nil)
        #expect(sizes.width(of: .game, in: .vertical) == 380)
    }

    @Test("Non-finite and non-positive values are not stored")
    func invalidValuesAreRejected() {
        var sizes = GameSidebarSizes()
        sizes.setWidth(.nan, of: .game, in: .single)
        sizes.setWidth(0, of: .game, in: .single)
        sizes.setFraction(.infinity, in: .bottom)

        #expect(sizes.isEmpty)
    }

    @Test("The bottom placement has its own scope")
    func scopeFollowsPlacement() {
        #expect(GameSidebarSizeScope(layout: .single, placement: .bottom) == .bottom)
        #expect(GameSidebarSizeScope(layout: .vertical, placement: .trailing) == .vertical)
        #expect(GameSidebarSizeScope(layout: .horizontal, placement: .trailing) == .horizontal)
    }
}
#endif
