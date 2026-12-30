// @copyright André Trettin

import CoreGraphics

/// The sizes the person dragged the sidebar panels to. The rules live in `GameSidebarSizes`;
/// these bind them to the layout that is showing and to the screen's measurements.
extension GameScreenModel {
    /// Which set of dragged sizes applies to the layout showing now.
    var sizeScope: GameSidebarSizeScope {
        GameSidebarSizeScope(layout: sidebarLayout, placement: sidebarPlacement)
    }

    /// The panel the split layouts' second slot shows: the Other View or the Battle Round.
    var splitSecondaryPanel: GameSidebarPanel {
        splitSecondaryIsBattle ? .battle : .modules
    }

    /// The width of `panel`: the dragged one, else the preset the Enlarge button switches.
    func panelWidth(_ panel: GameSidebarPanel) -> CGFloat {
        if let fitted = fittedWidth(of: panel) { return fitted }
        guard sidebarSizes.width(of: widthOwner(of: panel), in: sizeScope) != nil else { return sideBarWidth }
        return min(max(wantedWidth(of: panel), GameSidebarSizes.minimumPanelWidth), maximumPanelWidth(of: panel))
    }

    /// The widest `panel` can be: the share of the screen the sidebar may take, less the other
    /// column next to it in the vertical layout. Unbounded while the screen is not measured.
    func maximumPanelWidth(of panel: GameSidebarPanel) -> CGFloat {
        guard sidebarContainerWidth > 0 else { return .greatestFiniteMagnitude }
        var available = sidebarContainerWidth * Self.sidebarMaximumScreenShare
        if let other = columnBeside(panel) {
            available -= fittedWidth(of: other) ?? wantedWidth(of: other)
        }
        return max(GameSidebarSizes.minimumPanelWidth, available)
    }

    /// The width of `panel` when the two columns of the vertical layout were dragged to more than the screen has room for,
    /// as after it got smaller: they shrink in proportion. `nil` while they fit, or when neither was dragged.
    private func fittedWidth(of panel: GameSidebarPanel) -> CGFloat? {
        guard sidebarContainerWidth > 0, let other = columnBeside(panel),
              sidebarSizes.width(of: widthOwner(of: panel), in: sizeScope) != nil
                || sidebarSizes.width(of: widthOwner(of: other), in: sizeScope) != nil else { return nil }
        let share = sidebarContainerWidth * Self.sidebarMaximumScreenShare
        let wanted = wantedWidth(of: panel), otherWanted = wantedWidth(of: other)
        guard wanted + otherWanted > share else { return nil }
        let minimum = GameSidebarSizes.minimumPanelWidth
        return min(max(share * wanted / (wanted + otherWanted), minimum), max(minimum, share - minimum))
    }

    /// The column that stands next to `panel` in the vertical layout.
    private func columnBeside(_ panel: GameSidebarPanel) -> GameSidebarPanel? {
        guard sidebarLayout == .vertical, isSplitSidebarVisible else { return nil }
        return panel == .game ? splitSecondaryPanel : .game
    }

    /// The width `panel` was dragged to, or the preset, before the screen has its say.
    private func wantedWidth(of panel: GameSidebarPanel) -> CGFloat {
        sidebarSizes.width(of: widthOwner(of: panel), in: sizeScope) ?? sideBarWidth
    }

    /// The most of the screen's width the sidebar may take, so the game stays reachable.
    static let sidebarMaximumScreenShare: CGFloat = 0.8

    func setPanelWidth(_ width: CGFloat, of panel: GameSidebarPanel) {
        // Columns that do not fit are first kept at what is shown, so that the drag starts from there.
        if let other = columnBeside(panel), let otherShown = fittedWidth(of: other), let shown = fittedWidth(of: panel) {
            sidebarSizes.setWidth(otherShown, of: widthOwner(of: other), in: sizeScope)
            sidebarSizes.setWidth(shown, of: widthOwner(of: panel), in: sizeScope)
        }
        let clamped = min(max(width, GameSidebarSizes.minimumPanelWidth), maximumPanelWidth(of: panel))
        let owner = widthOwner(of: panel)
        guard sidebarSizes.width(of: owner, in: sizeScope) != clamped else { return }
        sidebarSizes.setWidth(clamped, of: owner, in: sizeScope)
    }

    /// Back to the preset, for the double tap on a handle.
    func resetPanelWidth(of panel: GameSidebarPanel) {
        sidebarSizes.resetWidth(of: widthOwner(of: panel), in: sizeScope)
    }

    /// The panel whose stored width `panel` uses. Every layout but the vertical one has a single
    /// column (the horizontal one stacks its two panels in it, the single one shows one at a
    /// time), so its panels share the Game View's width and any handle resizes them all.
    private func widthOwner(of panel: GameSidebarPanel) -> GameSidebarPanel {
        sizeScope == .vertical ? panel : .game
    }

    /// The share of the horizontal layout's height the top panel takes.
    var splitTopFraction: CGFloat {
        let range = GameSidebarSizes.splitFractionRange
        return min(max(sidebarSizes.fraction(in: .horizontal) ?? 0.5, range.lowerBound), range.upperBound)
    }

    func setSplitTopFraction(_ fraction: CGFloat) {
        let range = GameSidebarSizes.splitFractionRange
        sidebarSizes.setFraction(min(max(fraction, range.lowerBound), range.upperBound), in: .horizontal)
    }

    func resetSplitTopFraction() {
        sidebarSizes.resetFraction(in: .horizontal)
    }

    func setBottomSidebarHeightFraction(_ fraction: CGFloat) {
        let range = GameSidebarSizes.bottomFractionRange
        sidebarSizes.setFraction(min(max(fraction, range.lowerBound), range.upperBound), in: .bottom)
    }

    func resetBottomSidebarHeightFraction() {
        sidebarSizes.resetFraction(in: .bottom)
    }

    /// The share of the bottom panel's width the leading column takes in the vertical layout.
    var bottomColumnsLeadingFraction: CGFloat {
        let range = GameSidebarSizes.columnsFractionRange
        return min(max(sidebarSizes.fraction(in: .bottomColumns) ?? 0.5, range.lowerBound), range.upperBound)
    }

    func setBottomColumnsLeadingFraction(_ fraction: CGFloat) {
        let range = GameSidebarSizes.columnsFractionRange
        sidebarSizes.setFraction(min(max(fraction, range.lowerBound), range.upperBound), in: .bottomColumns)
    }

    func resetBottomColumnsLeadingFraction() {
        sidebarSizes.resetFraction(in: .bottomColumns)
    }

    func updateSidebarContainerSize(width: CGFloat, height: CGFloat) {
        let width = width.isFinite ? max(0, width) : 0
        let height = height.isFinite ? max(0, height) : 0
        if sidebarContainerWidth != width { sidebarContainerWidth = width }
        if sidebarContainerHeight != height { sidebarContainerHeight = height }
    }
}
